/**
 * Returns the YYYY-MM-DD business date in the given IANA timezone (default Asia/Kolkata).
 */
export function getBusinessDate(now: Date = new Date(), timeZone = 'Asia/Kolkata'): string {
  return new Intl.DateTimeFormat('en-CA', {
    timeZone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).format(now);
}

/**
 * Returns a UTC ISO-8601 timestamp string for event storage.
 */
export function nowUtcIso(now: Date = new Date()): string {
  return now.toISOString();
}

/**
 * Normalizes an Indian vehicle registration number to uppercase alphanumeric without spaces.
 */
export function normalizeRegistration(plate: string): string {
  return plate.trim().toUpperCase().replace(/[^A-Z0-9]/g, '');
}
