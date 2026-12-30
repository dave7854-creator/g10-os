import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { fileURLToPath, URL } from 'node:url';

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react()],
  resolve: {
    alias: {
      '@': fileURLToPath(new URL('./src', import.meta.url)),
    },
  },
  build: {
    rollupOptions: {
      output: {
        // Give this release a clean set of script URLs on the custom domain.
        entryFileNames: chunk => chunk.name === 'app' ? 'assets/staff-[hash].js' : 'assets/[name]-[hash].js',
        chunkFileNames: 'assets/module-[name]-[hash].js',
      },
      input: {
        main: fileURLToPath(new URL('./index.html', import.meta.url)),
        app: fileURLToPath(new URL('./app.html', import.meta.url)),
        operationsCallback: fileURLToPath(new URL('./operations-callback.html', import.meta.url)),
        towing: fileURLToPath(new URL('./towing.html', import.meta.url)),
        pay: fileURLToPath(new URL('./pay.html', import.meta.url)),
        privacy: fileURLToPath(new URL('./privacy.html', import.meta.url)),
        publicSite: fileURLToPath(new URL('./public-site.html', import.meta.url)),
        authCallback: fileURLToPath(new URL('./auth-callback.html', import.meta.url)),
      },
    },
  },
  optimizeDeps: {
    exclude: ['lucide-react'],
  },
});
