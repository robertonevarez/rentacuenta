/**
 * URL tokens (/t, /r, /i) are 16 random bytes in base64url: 22 characters. Anything else is
 * answered as unavailable without asking the backend.
 */
export function isUrlToken(token: string): boolean {
  return /^[A-Za-z0-9_-]{22}$/.test(token);
}
