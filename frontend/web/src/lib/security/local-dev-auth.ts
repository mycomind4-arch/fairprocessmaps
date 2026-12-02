const LOCAL_LOOPBACK_HOST = /^(?:localhost|127\.0\.0\.1|\[::1\])(?::\d+)?$/i;

/**
 * The fixed local development identity is an explicit opt-in and can never
 * be enabled in production, even if the environment variable is accidentally
 * copied into a production deployment.
 */
export function isLocalDevelopmentAuthEnabled(
  host: string,
  nodeEnv = process.env.NODE_ENV,
  enabled = process.env.FAIRPROCESS_ENABLE_LOCAL_DEV_AUTH,
): boolean {
  return nodeEnv === "development" && enabled === "true" && LOCAL_LOOPBACK_HOST.test(host.trim());
}
