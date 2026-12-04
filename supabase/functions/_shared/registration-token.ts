export type RegistrationTokenPayload = {
  name: string;
  nim: string;
  email: string;
  programStudy: string;
  expiresAt: number;
};

const encoder = new TextEncoder();

function encodeBase64Url(bytes: Uint8Array) {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function decodeBase64Url(value: string) {
  if (!/^[A-Za-z0-9_-]+$/.test(value) || value.length > 4096) {
    throw new Error("Invalid token encoding");
  }
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/");
  const padded = base64.padEnd(Math.ceil(base64.length / 4) * 4, "=");
  const binary = atob(padded);
  return Uint8Array.from(binary, character => character.charCodeAt(0));
}

async function getEncryptionKey(secret: string, usages: KeyUsage[]) {
  if (encoder.encode(secret).length < 32) {
    throw new Error("REGISTRATION_TOKEN_SECRET must be at least 32 bytes.");
  }
  const keyBytes = await crypto.subtle.digest("SHA-256", encoder.encode(secret));
  return crypto.subtle.importKey("raw", keyBytes, { name: "AES-GCM" }, false, usages);
}

export async function encryptRegistrationToken(payload: RegistrationTokenPayload, secret: string) {
  const key = await getEncryptionKey(secret, ["encrypt"]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const ciphertext = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    key,
    encoder.encode(JSON.stringify(payload)),
  );
  const tokenBytes = new Uint8Array(iv.length + ciphertext.byteLength);
  tokenBytes.set(iv);
  tokenBytes.set(new Uint8Array(ciphertext), iv.length);
  return encodeBase64Url(tokenBytes);
}

export async function decryptRegistrationToken(token: string, secret: string) {
  const key = await getEncryptionKey(secret, ["decrypt"]);
  try {
    const tokenBytes = decodeBase64Url(token);
    if (tokenBytes.length <= 12) return null;
    const plaintext = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: tokenBytes.slice(0, 12) },
      key,
      tokenBytes.slice(12),
    );
    const payload: unknown = JSON.parse(new TextDecoder().decode(plaintext));
    if (typeof payload !== "object" || payload === null || Array.isArray(payload)) return null;

    const registration = payload as Partial<RegistrationTokenPayload>;
    if (typeof registration.name !== "string"
        || typeof registration.nim !== "string"
        || typeof registration.email !== "string"
        || typeof registration.programStudy !== "string"
        || typeof registration.expiresAt !== "number"
        || registration.expiresAt <= Date.now()) {
      return null;
    }

    return registration as RegistrationTokenPayload;
  } catch {
    return null;
  }
}
