import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

// A stylesheet in <head> blocks the first paint, so index.html's loading splash
// wouldn't show until all the CSS had arrived. Placed after the splash it
// doesn't, and the app script still waits for it, so nothing renders unstyled.
const splashBeforeStyles = {
  name: 'splash-before-styles',
  apply: 'build',
  transformIndexHtml: {
    order: 'post',
    handler(html) {
      const links = html.match(/<link rel="stylesheet"[^>]*>/g) ?? []
      for (const link of links) html = html.replace(link, '')
      return html.replace('</body>', `${links.join('')}</body>`)
    },
  },
}

// https://vite.dev/config/
export default defineConfig({
  plugins: [react(), splashBeforeStyles],
  build: {
    // Staff phones can be old and stuck on the last browser their OS allows.
    target: ['chrome87', 'edge88', 'firefox78', 'safari14'],
    rolldownOptions: {
      output: {
        // Libraries change far less often than the app, so they get their own
        // files: after a deploy a phone only re-downloads the app code.
        codeSplitting: {
          groups: [
            { name: 'react', test: /node_modules[\\/](react|react-dom|react-router|react-router-dom|scheduler)[\\/]/ },
            { name: 'supabase', test: /node_modules[\\/]@supabase[\\/]/ },
          ],
        },
      },
    },
  },
})
