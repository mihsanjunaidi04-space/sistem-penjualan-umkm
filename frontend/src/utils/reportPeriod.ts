export function witaToday(): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Makassar',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(new Date())
  const values = Object.fromEntries(parts.map((part) => [part.type, part.value]))
  return `${values.year}-${values.month}-${values.day}`
}

function validCalendarDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false
  const [year, month, day] = value.split('-').map(Number)
  const parsed = new Date(Date.UTC(year, month - 1, day))
  return parsed.getUTCFullYear() === year && parsed.getUTCMonth() === month - 1 && parsed.getUTCDate() === day
}

export function validateReportPeriod(from: string, to: string): string | null {
  if (!from || !to) return 'Tanggal mulai dan tanggal akhir wajib diisi.'
  if (!validCalendarDate(from) || !validCalendarDate(to)) return 'Gunakan tanggal kalender yang valid.'
  const start = Date.parse(`${from}T00:00:00Z`)
  const end = Date.parse(`${to}T00:00:00Z`)
  if (start > end) return 'Tanggal mulai tidak boleh setelah tanggal akhir.'
  if ((end - start) / 86_400_000 + 1 > 366) return 'Rentang laporan maksimal 366 hari kalender.'
  return null
}
