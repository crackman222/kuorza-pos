import { getServiceKind } from '../lib/serviceCategories'

// Little two-tone vehicles for the queue cards and the service menu. `tone`
// paths are drawn lighter (see .vehicle-icon in App.css).
const SHAPES = {
  mobil: (
    <>
      <path d="M5 31v-5c0-3 2-5 5-5.5l3.5-7C14.5 11 16 10 18 10h10c2 0 3.5.8 4.7 2.5l5.3 8c3.5.5 5.5 2.5 5.5 5.5v5c0 1.5-1 2.5-2.5 2.5H7.5C6 33.5 5 32.5 5 31z" />
      <path className="tone" d="M15 20l2.6-5.2c.3-.5.7-.8 1.4-.8h3.5v6zM25.5 14H28c.8 0 1.4.3 1.8 1l3.2 5h-7.5z" />
      <circle cx="14.5" cy="33.5" r="5" /><circle className="tone" cx="14.5" cy="33.5" r="2" />
      <circle cx="34" cy="33.5" r="5" /><circle className="tone" cx="34" cy="33.5" r="2" />
    </>
  ),
  // Car wash: the same car under a cap of foam, with bubbles coming off it.
  cuciMobil: (
    <>
      <g transform="translate(0 6)">
        <path d="M5 31v-5c0-3 2-5 5-5.5l3.5-7C14.5 11 16 10 18 10h10c2 0 3.5.8 4.7 2.5l5.3 8c3.5.5 5.5 2.5 5.5 5.5v5c0 1.5-1 2.5-2.5 2.5H7.5C6 33.5 5 32.5 5 31z" />
        <path className="tone" d="M15 20l2.6-4.5h5.3V20zM25.5 15.5h5l2.5 4.5h-7.5z" />
        <circle cx="14.5" cy="33.5" r="5" /><circle className="tone" cx="14.5" cy="33.5" r="2" />
        <circle cx="34" cy="33.5" r="5" /><circle className="tone" cx="34" cy="33.5" r="2" />
      </g>
      <path
        className="foam"
        d="M14 21.5c-4 0-5-5-1.5-6.5-.5-4 4.5-6 7-3 2-4 8-3.5 9 .5 3.5-1.5 6.5 1.5 5.5 4.5 3 1.5 1.5 5.5-1.5 5-2 0-2.5-2-4.5-2s-2.5 2.5-5 2.5-2.5-2.5-4.5-2.5-2.5 1.5-4.5 1.5z"
      />
      <circle className="foam" cx="38" cy="10" r="3.5" />
      <circle className="foam" cx="9" cy="8" r="2.5" />
      <circle className="foam" cx="31" cy="4.5" r="2" />
    </>
  ),
  motor: (
    <>
      <path d="M28 9h5.5c1 0 1.8.6 2 1.6L39.5 30l-4 1-2.2-9.5L27.5 33H8c-2 0-3-1.5-2.6-3.5C6.3 25 9.5 22 14 22h8.5l2 5h1.3l6-11.5L31 13h-3c-2.6 0-2.6-4 0-4z" />
      <rect x="8" y="16.5" width="15.5" height="4.5" rx="2.2" />
      <circle cx="13" cy="34" r="5" /><circle className="tone" cx="13" cy="34" r="2" />
      <circle cx="38" cy="34" r="5" /><circle className="tone" cx="38" cy="34" r="2" />
    </>
  ),
  helm: (
    <>
      <path d="M6 28C6 16 14 9 25 9c10.5 0 17.5 7 17.5 17 0 1.5-.8 2.5-2.5 2.5H28.5l-2 6c-.6 2-2 3-4 3H13c-4.5 0-7-3.5-7-9.5z" />
      <path className="tone" d="M27 16.5c6 0 10 2.7 11.2 7.5H25.5c-4.5 0-4.5-7.5 1.5-7.5z" />
    </>
  ),
  lainnya: (
    <>
      <circle cx="20" cy="28" r="12" /><circle cx="36" cy="15" r="6.5" /><circle cx="37" cy="34" r="3.5" />
      <path className="tone" d="M12.5 26a8 8 0 0 1 6-5.5c1.8-.4 2.4 2 .7 2.6a6 6 0 0 0-4 3.8c-.6 1.7-3.2.9-2.7-.9z" />
    </>
  ),
}

// `name` is one or more service names ("Motor Basic Wash - S"). The vehicle can
// be anywhere in it, since older names read "Cuci Mobil". No vehicle: bubbles.
export function VehicleIcon({ name }) {
  const key = /\b(mobil|motor|helm)\b/i.exec(name)?.[1].toLowerCase() ?? 'lainnya'
  const shape = key === 'mobil' && getServiceKind({ name }).key === 'cuci' ? 'cuciMobil' : key
  return (
    <span className={`vehicle-icon vehicle-icon-${key}`} aria-hidden="true">
      <svg viewBox="0 0 48 48">{SHAPES[shape]}</svg>
    </span>
  )
}
