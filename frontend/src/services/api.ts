import axios from 'axios'

export class ApiError extends Error {
  readonly status?: number
  readonly code?: string

  constructor(message: string, status?: number, code?: string) {
    super(message)
    this.name = 'ApiError'
    this.status = status
    this.code = code
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null
}

async function errorPayload(data: unknown): Promise<Record<string, unknown> | null> {
  if (typeof Blob !== 'undefined' && data instanceof Blob) {
    try {
      const parsed: unknown = JSON.parse(await data.text())
      return isRecord(parsed) ? parsed : null
    } catch {
      return null
    }
  }

  return isRecord(data) ? data : null
}

function stringValue(value: unknown): string | undefined {
  return typeof value === 'string' ? value : undefined
}

const api = axios.create({
  baseURL: import.meta.env.VITE_API_BASE_URL ?? 'http://localhost:3000',
  timeout: 8000,
  headers: {
    'Content-Type': 'application/json',
  },
})

api.interceptors.request.use((config) => {
  const token = localStorage.getItem('umkm_token')

  if (token) {
    config.headers = config.headers ?? {}
    config.headers.Authorization = `Bearer ${token}`
  }

  return config
})

api.interceptors.response.use(
  (response) => response.data,
  async (error: unknown) => {
    const response = isRecord(error) && isRecord(error.response) ? error.response : null
    const status = typeof response?.status === 'number' ? response.status : undefined

    if (status === 401) {
      localStorage.removeItem('umkm_token')
      localStorage.removeItem('umkm_user')
      window.dispatchEvent(new Event('auth:unauthorized'))
    }

    const payload = await errorPayload(response?.data)
    const nestedError = payload && isRecord(payload.error) ? payload.error : null
    const message = stringValue(nestedError?.message)
      ?? stringValue(payload?.message)
      ?? (status === 403 ? 'Akses ditolak.' : 'Terjadi kesalahan saat memproses permintaan.')
    const code = stringValue(nestedError?.code)

    return Promise.reject(new ApiError(message, status, code))
  },
)

export default api
