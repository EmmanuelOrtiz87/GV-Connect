import { randomBytes } from 'node:crypto';
export const encryptionKeys = [
  'ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY',
  'ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY',
  'ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT',
] as const;
/** Initialize only when entirely absent. Never rotate or repair a partial identity. */
export function encryptionIdentity(source: Record<string, string>): Record<string, string> {
  const count = encryptionKeys.filter((key) => !!source[key]).length;
  if (count !== 0 && count !== encryptionKeys.length)
    throw Error('Partial encryption identity requires manual recovery');
  if (!count)
    return Object.fromEntries(encryptionKeys.map((key) => [key, randomBytes(48).toString('hex')]));
  for (const key of encryptionKeys)
    if (source[key].length < 24 || /[\r\n\x00$]|REPLACE|CHANGE_ME/.test(source[key]))
      throw Error('Unsupported encryption identity');
  return Object.fromEntries(encryptionKeys.map((key) => [key, source[key]]));
}
export function encryptionCandidate(args: string[]): string | undefined {
  const flag = '--encryption-image';
  if (!args.includes(flag)) return undefined;
  const image = args[args.indexOf(flag) + 1];
  if (
    !args.includes('--encryption-drill') ||
    args.filter((value) => value === flag).length !== 1 ||
    !/^sha256:[a-f0-9]{64}$/.test(image ?? '')
  )
    throw Error('Encryption candidate requires a drill and one immutable image');
  return image;
}
