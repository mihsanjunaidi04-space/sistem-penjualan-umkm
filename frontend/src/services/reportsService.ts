import api, { ApiError } from './api'
import type {
  AnalyticsFilters,
  AnalyticsReport,
  ApiEnvelope,
  CsvReport,
  DashboardSummary,
  ReportFilters,
} from '../types/reports'
export { witaToday } from '../utils/reportPeriod'

const csvReports: CsvReport[] = ['sales', 'orders', 'products']

function isCsvReport(report: string): report is CsvReport {
  return csvReports.includes(report as CsvReport)
}

export function csvFilename(report: CsvReport, filters: ReportFilters, groupBy?: 'day' | 'month'): string {
  const name = report === 'products' ? report : `${report}-${groupBy ?? 'day'}`
  return `${name}-${filters.from}-to-${filters.to}.csv`
}

export const reportsService = {
  analytics: async (filters: AnalyticsFilters): Promise<ApiEnvelope<AnalyticsReport>> =>
    (await api.get('/admin/reports/analytics', { params: filters })) as unknown as ApiEnvelope<AnalyticsReport>,

  dashboard: async (filters: ReportFilters): Promise<ApiEnvelope<DashboardSummary>> =>
    (await api.get('/admin/reports/dashboard', { params: filters })) as unknown as ApiEnvelope<DashboardSummary>,

  exportCsv: async (
    report: CsvReport,
    filters: ReportFilters,
    groupBy?: 'day' | 'month',
  ): Promise<{ blob: Blob; filename: string }> => {
    if (!isCsvReport(report)) {
      throw new ApiError('Jenis ekspor tidak tersedia.', 422, 'REPORT_TYPE_INVALID')
    }
    if (report !== 'products' && groupBy !== 'day' && groupBy !== 'month') {
      throw new ApiError('Grouping ekspor tidak valid.', 422, 'REPORT_GROUP_BY_INVALID')
    }

    const params = report === 'products' ? filters : { ...filters, group_by: groupBy }
    const blob = (await api.get(`/admin/reports/${report}.csv`, {
      params,
      responseType: 'blob',
      headers: { Accept: 'text/csv' },
    })) as unknown as Blob

    if (!(blob instanceof Blob) || !blob.type.toLowerCase().includes('text/csv')) {
      throw new ApiError('Server tidak mengembalikan file CSV yang valid.', 502, 'INVALID_EXPORT_RESPONSE')
    }

    return { blob, filename: csvFilename(report, filters, groupBy) }
  },
}
