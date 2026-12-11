import { NextRequest, NextResponse } from "next/server";
import { getCloudflareContext } from "@opennextjs/cloudflare";
import { requireAuth, requireAuthz, resolveProjectOrg, verifyOrgAccess } from "@/lib/security/middleware";
import { humanActor, emitTimelineEvent, emitAuditEvent } from "@/lib/security/events";
import { runIntelligence, runAnalysis } from "@/lib/auto-triggers";
import { VALID_PROJECT_STATUSES, isValidProjectStatus } from "@/lib/security/admin-validation";

export const runtime = "nodejs";

// GET — list projects for a property (org-scoped)
export async function GET(req: NextRequest) {
  try {
    const auth = await requireAuth(req);
    if (!auth.ok) return auth.response;
    const user = auth.user;

    const propertyId = req.nextUrl.searchParams.get("propertyId");
    if (!propertyId) {
      return NextResponse.json(
        { error: "propertyId is required" },
        { status: 400, headers: { "Cache-Control": "no-store" } },
      );
    }

    const { env } = getCloudflareContext();

    // Properties are shared, but projects are org-scoped
    const { results } = await env.DB.prepare(
      "SELECT * FROM projects WHERE property_id = ? AND organization_id = ? ORDER BY opened_at DESC",
    )
      .bind(propertyId, user.organization_id)
      .all();

    return NextResponse.json(results, { headers: { "Cache-Control": "no-store" } });
  } catch (err) {
    return NextResponse.json(
      { error: String(err), stack: (err as Error)?.stack },
      { status: 500, headers: { "Cache-Control": "no-store" } },
    );
  }
}

interface CreateProjectBody {
  name: string;
  case_type: string;
  department?: string;
}

// POST — create project (org-scoped, auto-triggers recon + analysis)
export async function POST(req: NextRequest) {
  try {
    const auth = await requireAuth(req);
    if (!auth.ok) return auth.response;
    const user = auth.user;

    const propertyId = req.nextUrl.searchParams.get("propertyId");
    if (!propertyId) {
      return NextResponse.json(
        { error: "propertyId is required" },
        { status: 400, headers: { "Cache-Control": "no-store" } },
      );
    }

    const body = (await req.json()) as CreateProjectBody;
    if (!body.name?.trim() || !body.case_type) {
      return NextResponse.json(
        { error: "name and case_type are required" },
        { status: 400, headers: { "Cache-Control": "no-store" } },
      );
    }

    const authz = requireAuthz(user, "case.update");
    if (!authz.ok) return authz.response;

    const { env, ctx } = getCloudflareContext();
    const db = env.DB;

    // Fail with a clear 404/409 before hitting a foreign-key constraint.
    const propertyRow = await db.prepare("SELECT id FROM properties WHERE id = ?").bind(propertyId).first();
    if (!propertyRow) {
      return NextResponse.json({ error: "Property not found" }, { status: 404, headers: { "Cache-Control": "no-store" } });
    }
    const organizationRow = await db.prepare("SELECT id FROM organizations WHERE id = ?").bind(user.organization_id).first();
    if (!organizationRow) {
      return NextResponse.json({ error: "User organization not found" }, { status: 409, headers: { "Cache-Control": "no-store" } });
    }

    const projectId = crypto.randomUUID();
    const caseId = crypto.randomUUID();
    const caseProjectId = crypto.randomUUID();
    const now = new Date().toISOString();

    // D1's batch adapter in the local OpenNext runtime can evaluate
    // dependent FK inserts before their parent rows are visible. Execute
    // parent rows first, then the link, and compensate on failure so a
    // partially-created case is never left behind.
    let insertStage = "project";
    try {
      await db.prepare(
        `INSERT INTO projects (id, property_id, name, case_type, department, organization_id)
         VALUES (?, ?, ?, ?, ?, ?)`,
      )
        .bind(projectId, propertyId, body.name.trim(), body.case_type, body.department ?? null, user.organization_id)
        .run();

      insertStage = "case";
      await db.prepare(
        `INSERT INTO cases (id, organization_id, name, case_type)
         VALUES (?, ?, ?, ?)`,
      )
        .bind(caseId, user.organization_id, body.name.trim(), body.case_type)
        .run();

      insertStage = "case_project";
      await db.prepare(
        `INSERT INTO case_projects (id, case_id, project_id, role)
         VALUES (?, ?, ?, 'primary')`,
      )
        .bind(caseProjectId, caseId, projectId)
        .run();
    } catch (insertError) {
      // These IDs are freshly generated for this request, so cleanup cannot
      // remove another user's data.
      await db.prepare("DELETE FROM case_projects WHERE id = ?").bind(caseProjectId).run().catch(() => {});
      await db.prepare("DELETE FROM cases WHERE id = ? AND organization_id = ?").bind(caseId, user.organization_id).run().catch(() => {});
      await db.prepare("DELETE FROM projects WHERE id = ? AND organization_id = ?").bind(projectId, user.organization_id).run().catch(() => {});
      throw new Error(`Failed to create ${insertStage}: ${insertError instanceof Error ? insertError.message : String(insertError)}`);
    }

    const created = await env.DB.prepare("SELECT * FROM projects WHERE id = ?").bind(projectId).first();

    // Emit timeline event with actor provenance
    const actor = humanActor(user);
    await emitTimelineEvent({
      db,
      projectId,
      eventDate: now.slice(0, 10),
      eventType: "project_created",
      description: `Project created: ${body.name.trim()}`,
      actor,
    });

    await emitAuditEvent({
      db,
      actor,
      action: "case.update",
      resourceType: "project",
      resourceId: projectId,
      detail: `Project '${body.name.trim()}' created by ${user.name}`,
    });

    // Auto-trigger recon + analysis
    const autoTrigger = Promise.allSettled([
      runIntelligence(projectId),
      runAnalysis(projectId),
    ]);

    if (ctx?.waitUntil) {
      ctx.waitUntil(autoTrigger);
      return NextResponse.json(created, { status: 201, headers: { "Cache-Control": "no-store" } });
    }

    await autoTrigger;
    return NextResponse.json(created, { status: 201, headers: { "Cache-Control": "no-store" } });
  } catch (err) {
    return NextResponse.json(
      { error: String(err), stack: (err as Error)?.stack },
      { status: 500, headers: { "Cache-Control": "no-store" } },
    );
  }
}

// PATCH — update project status (org-scoped). Currently only status is
// writable here. "archived" is the reversible replacement for what used to
// be a fake "Delete Project" button in AdminPanel.tsx that only cleared
// localStorage — this app's own conventions (evidence withdrawal instead of
// deletion, superseded findings instead of deletion) don't have a place for
// an actual destructive project delete, so this route doesn't offer one.
export async function PATCH(req: NextRequest) {
  try {
    const auth = await requireAuth(req);
    if (!auth.ok) return auth.response;
    const user = auth.user;

    const projectId = req.nextUrl.searchParams.get("id");
    if (!projectId) {
      return NextResponse.json(
        { error: "id is required" },
        { status: 400, headers: { "Cache-Control": "no-store" } },
      );
    }

    const body = (await req.json()) as { status?: string };
    if (!isValidProjectStatus(body.status)) {
      return NextResponse.json(
        { error: `status must be one of: ${VALID_PROJECT_STATUSES.join(", ")}` },
        { status: 400, headers: { "Cache-Control": "no-store" } },
      );
    }

    const authz = requireAuthz(user, "case.update");
    if (!authz.ok) return authz.response;

    const { env } = getCloudflareContext();
    const db = env.DB;

    const projectOrg = await resolveProjectOrg(db, projectId);
    if (!verifyOrgAccess(user, projectOrg)) {
      return NextResponse.json(
        { error: "Project not found" },
        { status: 404, headers: { "Cache-Control": "no-store" } },
      );
    }

    const closedAt = body.status === "closed" || body.status === "archived" ? "datetime('now')" : "NULL";
    await db
      .prepare(`UPDATE projects SET status = ?, closed_at = ${closedAt}, updated_at = datetime('now') WHERE id = ?`)
      .bind(body.status, projectId)
      .run();

    const actor = humanActor(user);
    await emitAuditEvent({
      db,
      actor,
      action: "case.update",
      resourceType: "project",
      resourceId: projectId,
      detail: `Status changed to '${body.status}' by ${user.name}`,
    });

    return NextResponse.json(
      { status: "ok" },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (err) {
    return NextResponse.json(
      { error: String(err) },
      { status: 500, headers: { "Cache-Control": "no-store" } },
    );
  }
}
