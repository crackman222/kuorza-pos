import { useWashProofUpload } from './useWashProofUpload'
import { Icon } from './Icon'
import { useLanguage } from '../context/useLanguage'

// Each press adds one more photo; the chip shows how many there are.
export function WashProofButton({ treatmentId, photoCount = 0, full = false, onUploaded, onError }) {
  const { t } = useLanguage()
  const hasPhoto = photoCount > 0
  const { open, uploading, error, capture } = useWashProofUpload({ treatmentId, full, onUploaded, onError })

  return (
    <>
      <span
        className={`wash-proof-btn ${hasPhoto ? 'has-photo' : ''} ${error ? 'has-error' : ''}`}
        onClick={(e) => {
          e.preventDefault()
          e.stopPropagation()
          open()
        }}
        title={error ? t(error) : hasPhoto ? t('Tambah bukti foto') : t('Unggah bukti foto')}
        role="button"
        aria-label={hasPhoto ? t('Tambah bukti foto cuci') : t('Unggah bukti foto cuci')}
      >
        {uploading ? '…' : <><Icon name={hasPhoto ? 'check' : 'camera'} /> {t('Foto')}{hasPhoto && ` ${photoCount}`}</>}
      </span>
      {capture}
    </>
  )
}
