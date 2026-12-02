import { describe, expect, it } from "vitest";
import { isLocalDevelopmentAuthEnabled } from "../local-dev-auth";

describe("local development auth opt-in", () => {
  it("is disabled by default even for localhost", () => {
    expect(isLocalDevelopmentAuthEnabled("localhost:3000", "development", undefined)).toBe(false);
  });

  it("allows the fixed identity only with explicit development opt-in", () => {
    expect(isLocalDevelopmentAuthEnabled("localhost:3000", "development", "true")).toBe(true);
    expect(isLocalDevelopmentAuthEnabled("127.0.0.1:3000", "development", "true")).toBe(true);
    expect(isLocalDevelopmentAuthEnabled("[::1]:3000", "development", "true")).toBe(true);
  });

  it("never enables the bypass in production", () => {
    expect(isLocalDevelopmentAuthEnabled("localhost:3000", "production", "true")).toBe(false);
  });

  it("does not treat lookalike or remote hosts as loopback", () => {
    for (const host of ["localhost.attacker.example", "127.0.0.1.attacker.example", "192.168.1.10:3000", "example.com"]) {
      expect(isLocalDevelopmentAuthEnabled(host, "development", "true"), host).toBe(false);
    }
  });

  it("requires the flag value to be exactly true", () => {
    expect(isLocalDevelopmentAuthEnabled("localhost:3000", "development", "1")).toBe(false);
    expect(isLocalDevelopmentAuthEnabled("localhost:3000", "development", "TRUE")).toBe(false);
  });
});
