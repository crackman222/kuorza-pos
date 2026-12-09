import { Component, Suspense } from 'react'
import { useLocation } from 'react-router-dom'
import { useLanguage } from '../context/useLanguage'

class ErrorCatcher extends Component {
  state = { failed: false }

  static getDerivedStateFromError() {
    return { failed: true }
  }

  render() {
    return this.state.failed ? this.props.fallback : this.props.children
  }
}

// Wraps the pages that load on demand (see App.jsx): the loading bubbles while
// one arrives, and a retry if it can't — no signal, or a tab left open across
// a deploy, whose old page files are gone. Reloading fixes both. Keyed by path
// so moving to another page clears the error.
export function PageBoundary({ children }) {
  const { t } = useLanguage()
  const { pathname } = useLocation()

  return (
    <ErrorCatcher
      key={pathname}
      fallback={
        <div className="riwayat-empty">
          <p>{t('Halaman gagal dimuat. Periksa koneksi, lalu muat ulang.')}</p>
          <button type="button" className="btn-primary" onClick={() => window.location.reload()}>
            {t('Muat Ulang')}
          </button>
        </div>
      }
    >
      <Suspense fallback={<p className="riwayat-loading">{t('Memuat...')}</p>}>{children}</Suspense>
    </ErrorCatcher>
  )
}
