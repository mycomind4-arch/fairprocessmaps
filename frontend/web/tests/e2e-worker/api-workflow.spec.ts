import { test, expect, request as playwrightRequest } from "@playwright/test";

const TEST_EMAIL = "fairprocess-e2e@example.test";
const TEST_PASSWORD = "Local-E2E-Only-Password-42!";
const BOOTSTRAP_TOKEN = "local-e2e-bootstrap-token";

test("local end-to-end: bootstrap, sign in, create case, upload evidence, read timeline and summary", async ({ request }) => {
  const bootstrap = await request.post("/api/v1/admin/bootstrap", {
    headers: { "X-Bootstrap-Token": BOOTSTRAP_TOKEN },
    data: {
      email: TEST_EMAIL,
      name: "FairProcess Local E2E",
      password: TEST_PASSWORD,
      organizationName: "FairProcess Local E2E",
    },
  });

  // The local test database persists between runs. Bootstrap is deliberately
  // self-disabling, so an existing local test admin is expected on reruns.
  expect([201, 403]).toContain(bootstrap.status());

  const login = await request.post("/api/v1/auth/login", {
    data: { email: TEST_EMAIL, password: TEST_PASSWORD },
  });
  const loginBody = await login.json();
  expect(login.status(), JSON.stringify(loginBody)).toBe(200);

  const setCookie = login.headers()["set-cookie"] ?? "";
  const cookieMatch = setCookie.match(/(?:^|;\s*)fp_session=([^;]+)/);
  expect(cookieMatch, "login must issue the fp_session cookie").not.toBeNull();

  const api = await playwrightRequest.newContext({
    baseURL: "http://127.0.0.1:8790",
    extraHTTPHeaders: { Cookie: `fp_session=${cookieMatch![1]}` },
  });

  try {
    const organizationResponse = await api.get("/api/v1/admin/organization");
    const organizationBody = await organizationResponse.json();
    expect(organizationResponse.status(), JSON.stringify(organizationBody)).toBe(200);

    const apn = `FP-E2E-${Date.now()}`;
    const propertyResponse = await api.post("/api/v1/properties/resolve", {
      data: {
        apn,
        address: "100 Test Lane",
        city: "Eureka",
        zoning: "R-1",
        acres: 0.5,
        lng: -124.1,
        lat: 40.8,
      },
    });
    const property = await propertyResponse.json();
    expect(propertyResponse.status(), JSON.stringify(property)).toBe(201);
    expect(property.id, JSON.stringify(property)).toBeTruthy();

    const propertyAgainResponse = await api.post("/api/v1/properties/resolve", {
      data: { apn },
    });
    const propertyAgain = await propertyAgainResponse.json();
    expect(propertyAgainResponse.status(), JSON.stringify(propertyAgain)).toBe(200);
    expect(propertyAgain.id).toBe(property.id);

    const projectResponse = await api.post(
      `/api/v1/property-projects?propertyId=${encodeURIComponent(property.id)}`,
      { data: { name: `Local E2E ${apn}`, case_type: "code_enforcement" } },
    );
    const project = await projectResponse.json();
    expect(projectResponse.status(), JSON.stringify(project)).toBe(201);
    expect(project.id).toBeTruthy();

    const casesResponse = await api.get("/api/v1/cases");
    const cases = await casesResponse.json();
    expect(casesResponse.status(), JSON.stringify(cases)).toBe(200);
    const caseRecord = cases.items.find((item: { legacyProjectId?: string }) => item.legacyProjectId === project.id);
    expect(caseRecord, "created project must be linked to a canonical case").toBeTruthy();

    const upload = await api.post("/api/v1/evidence/upload", {
      multipart: {
        projectId: project.id,
        deferReading: "true",
        files: {
          name: "notice-of-violation.txt",
          mimeType: "text/plain",
          buffer: Buffer.from(
            "NOTICE OF VIOLATION\nDate: 2026-11-15\nProperty: 100 Test Lane, Eureka, CA\nThe county requests correction of the cited condition within 30 days.\n",
          ),
        },
      },
    });
    const uploadBody = await upload.json();
    expect(upload.status(), JSON.stringify(uploadBody)).toBe(200);
    expect(uploadBody.uploaded).toBe(1);

    const evidenceResponse = await api.get(
      `/api/v1/evidence/upload?projectId=${encodeURIComponent(project.id)}`,
    );
    const evidence = await evidenceResponse.json();
    expect(evidenceResponse.status(), JSON.stringify(evidence)).toBe(200);
    expect(evidence.items).toHaveLength(1);
    expect(evidence.items[0].extracted_text).toContain("NOTICE OF VIOLATION");

    const evidenceDownload = await api.get(
      `/api/v1/evidence/download?id=${encodeURIComponent(evidence.items[0].id)}`,
    );
    expect(evidenceDownload.status()).toBe(200);
    expect((await evidenceDownload.text())).toContain("NOTICE OF VIOLATION");

    const timelineResponse = await api.get(
      `/api/v1/timeline?projectId=${encodeURIComponent(project.id)}`,
    );
    const timeline = await timelineResponse.json();
    expect(timelineResponse.status(), JSON.stringify(timeline)).toBe(200);
    expect(timeline.items.some((item: { event_type: string }) => item.event_type === "evidence_uploaded")).toBeTruthy();

    // Exercise the actual policy engine with a short notice-to-fine interval.
    // The Humboldt pack is still marked legal_review_required, so results must
    // remain provisional and describe the record rather than declare a violation.
    const noticeEvent = await api.post(
      "/api/v1/timeline?projectId=" + encodeURIComponent(project.id),
      {
        data: {
          event_date: "2026-11-15",
          event_type: "notice_sent",
          description: "Test notice served for policy-engine verification.",
        },
      },
    );
    const noticeBody = await noticeEvent.json();
    expect(noticeEvent.status(), JSON.stringify(noticeBody)).toBe(201);
    expect(noticeBody.analysis?.provisional).toBe(true);

    const fineEvent = await api.post(
      "/api/v1/timeline?projectId=" + encodeURIComponent(project.id),
      {
        data: {
          event_date: "2026-11-20",
          event_type: "fine_imposed",
          description: "Test fine recorded five days after notice.",
        },
      },
    );
    const fineBody = await fineEvent.json();
    expect(fineEvent.status(), JSON.stringify(fineBody)).toBe(201);
    expect(fineBody.analysis?.findings).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ rule: "notice_timing", status: "Observed" }),
        expect.objectContaining({ rule: "hearing_right", status: "NotLocated" }),
      ]),
    );

    const findingsResponse = await api.get(
      "/api/v1/findings?projectId=" + encodeURIComponent(project.id),
    );
    const findingsBody = await findingsResponse.json();
    expect(findingsResponse.status(), JSON.stringify(findingsBody)).toBe(200);
    expect(findingsBody.items).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ rule: "notice_timing" }),
        expect.objectContaining({ rule: "hearing_right" }),
      ]),
    );

    const detailResponse = await api.get(`/api/v1/cases/${caseRecord.id}`);
    const detail = await detailResponse.json();
    expect(detailResponse.status(), JSON.stringify(detail)).toBe(200);
    expect(detail.legacyProjectId).toBe(project.id);
    expect(detail.evidenceCount).toBe(1);

    const summaryResponse = await api.get(`/api/v1/cases/${caseRecord.id}/summary`);
    const summary = await summaryResponse.json();
    expect(summaryResponse.status(), JSON.stringify(summary)).toBe(200);
    expect(summary.ok).toBe(true);
    expect(summary.data).toBeTruthy();

    const caseTimelineResponse = await api.get(`/api/v1/cases/${caseRecord.id}/timeline`);
    const caseTimeline = await caseTimelineResponse.json();
    expect(caseTimelineResponse.status(), JSON.stringify(caseTimeline)).toBe(200);
    expect(caseTimeline.ok).toBe(true);

    const graphResponse = await api.get(`/api/v1/cases/${caseRecord.id}/graph`);
    const graph = await graphResponse.json();
    expect(graphResponse.status(), JSON.stringify(graph)).toBe(200);
    expect(graph.ok).toBe(true);

    const focusResponse = await api.get(`/api/v1/cases/${caseRecord.id}/focus`);
    const focus = await focusResponse.json();
    expect(focusResponse.status(), JSON.stringify(focus)).toBe(200);
    expect(focus.ok).toBe(true);

    const draftResponse = await api.post(`/api/v1/cases/${caseRecord.id}/response-drafts`, {
      data: {
        title: "Local E2E Response",
        recipient_name: "County Code Enforcement Office",
        recipient_address1: "100 Civic Center Drive",
        recipient_city: "Eureka",
        recipient_state: "CA",
        recipient_postal_code: "95501",
        recipient_country: "US",
        subject: `Response regarding ${apn}`,
        body: "This is a local end-to-end test response. It requests the underlying evidence, inspection records, applicable code provisions, and a reasonable opportunity to respond.",
      },
    });
    const draft = await draftResponse.json();
    expect(draftResponse.status(), JSON.stringify(draft)).toBe(201);
    expect(draft.data.id).toBeTruthy();

    const finalizeResponse = await api.post(
      `/api/v1/cases/${caseRecord.id}/response-drafts/${draft.data.id}/finalize`,
    );
    const finalized = await finalizeResponse.json();
    expect(finalizeResponse.status(), JSON.stringify(finalized)).toBe(200);
    expect(finalized.data.status).toBe("finalized");
    expect(finalized.data.evidence.id).toBeTruthy();

    const pdfDownload = await api.get(
      `/api/v1/evidence/download?id=${encodeURIComponent(finalized.data.evidence.id)}`,
    );
    expect(pdfDownload.status()).toBe(200);
    const pdfBytes = await pdfDownload.body();
    expect(pdfBytes.subarray(0, 4).toString()).toBe("%PDF");
    expect(pdfBytes.byteLength).toBeGreaterThan(500);

    const communicationResponse = await api.post(
      `/api/v1/cases/${caseRecord.id}/communications`,
      {
        headers: { "Idempotency-Key": `local-e2e-${apn}` },
        data: {
          purpose: "formal_notice_response",
          mail_class: "certified",
          source_document_id: finalized.data.evidence.id,
          recipient_name: "County Code Enforcement Office",
          recipient_address1: "100 Civic Center Drive",
          recipient_city: "Eureka",
          recipient_state: "CA",
          recipient_postal_code: "95501",
          recipient_country: "US",
          matter_reference: apn,
        },
      },
    );
    const communication = await communicationResponse.json();
    expect(communicationResponse.status(), JSON.stringify(communication)).toBe(201);
    expect(communication.data.status).toBe("draft");

    const communicationsResponse = await api.get(`/api/v1/cases/${caseRecord.id}/communications`);
    const communications = await communicationsResponse.json();
    expect(communicationsResponse.status(), JSON.stringify(communications)).toBe(200);
    expect(communications.data.some((item: { id: string }) => item.id === communication.data.id)).toBeTruthy();
  } finally {
    await api.dispose();
  }
});
