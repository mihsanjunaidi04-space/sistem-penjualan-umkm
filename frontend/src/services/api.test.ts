import { afterEach, describe, expect, it, vi } from 'vitest'
import api from './api'

describe('API unauthorized response handling', () => {
  const originalAdapter = api.defaults.adapter

  afterEach(() => {
    api.defaults.adapter = originalAdapter
    localStorage.clear()
  })

  it('clears local credentials and dispatches the established unauthorized event on HTTP 401', async () => {
    localStorage.setItem('umkm_token', 'test-token')
    localStorage.setItem('umkm_user', '{"id":1}')
    const unauthorizedHandler = vi.fn()
    window.addEventListener('auth:unauthorized', unauthorizedHandler)
    api.defaults.adapter = vi.fn(async (config) => Promise.reject({
      config,
      response: {
        status: 401,
        data: { error: { code: 'AUTHENTICATION_REQUIRED', message: 'Silakan masuk kembali.' } },
      },
    })) as typeof api.defaults.adapter

    try {
      await expect(api.get('/admin/inventory-movements')).rejects.toMatchObject({
        name: 'ApiError',
        status: 401,
        code: 'AUTHENTICATION_REQUIRED',
        message: 'Silakan masuk kembali.',
      })

      expect(localStorage.getItem('umkm_token')).toBeNull()
      expect(localStorage.getItem('umkm_user')).toBeNull()
      expect(unauthorizedHandler).toHaveBeenCalledTimes(1)
    } finally {
      window.removeEventListener('auth:unauthorized', unauthorizedHandler)
    }
  })

  it('decodes a JSON error returned as a Blob and preserves its API code', async () => {
    const data = new Blob([JSON.stringify({ error: { code: 'export_limit_exceeded', message: 'Ekspor melewati batas.' } })], {
      type: 'application/json',
    })
    api.defaults.adapter = vi.fn(async (config) => Promise.reject({
      config,
      response: { status: 422, data },
    })) as typeof api.defaults.adapter

    await expect(api.get('/admin/reports/sales.csv', { responseType: 'blob' })).rejects.toMatchObject({
      name: 'ApiError',
      status: 422,
      code: 'export_limit_exceeded',
      message: 'Ekspor melewati batas.',
    })
  })

  it('uses a safe fallback for an undecodable Blob error', async () => {
    api.defaults.adapter = vi.fn(async (config) => Promise.reject({
      config,
      response: { status: 422, data: new Blob(['not-json'], { type: 'application/octet-stream' }) },
    })) as typeof api.defaults.adapter

    await expect(api.get('/admin/reports/sales.csv', { responseType: 'blob' })).rejects.toMatchObject({
      name: 'ApiError',
      status: 422,
      message: 'Terjadi kesalahan saat memproses permintaan.',
    })
  })
})
