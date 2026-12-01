import { render, screen } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { AppRouter } from './AppRouter'
import { useAuth } from './AuthProvider'

vi.mock('./AuthProvider', () => ({ useAuth: vi.fn() }))
vi.mock('../pages/AdminReportsPage', () => ({ AdminReportsPage: () => <h2>Admin reports test route</h2> }))

describe('admin reports routing', () => {
  beforeEach(() => {
    window.history.pushState({}, '', '/admin/reports')
    vi.mocked(useAuth).mockReturnValue({
      user: {
        id: 7,
        name: 'Admin',
        email: 'admin@example.test',
        role: 'admin',
        is_active: true,
        created_at: '2026-11-01T00:00:00Z',
        updated_at: '2026-11-01T00:00:00Z',
      },
      token: 'test-token', isAuthenticated: true,
      logout: vi.fn(), login: vi.fn(), register: vi.fn(), logoutError: null,
    })
  })

  it('renders the report page under the admin guard and links Reports to its route', () => {
    render(<AppRouter />)
    expect(screen.getByRole('heading', { name: 'Admin reports test route' })).toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Laporan' })).toHaveAttribute('href', '/admin/reports')
  })

  it('does not render the admin report page for a customer role', () => {
    vi.mocked(useAuth).mockReturnValue({
      user: {
        id: 8,
        name: 'Customer',
        email: 'customer@example.test',
        role: 'customer',
        is_active: true,
        created_at: '2026-11-01T00:00:00Z',
        updated_at: '2026-11-01T00:00:00Z',
      },
      token: 'test-token', isAuthenticated: true,
      logout: vi.fn(), login: vi.fn(), register: vi.fn(), logoutError: null,
    })
    render(<AppRouter />)
    expect(screen.queryByRole('heading', { name: 'Admin reports test route' })).not.toBeInTheDocument()
  })
})
