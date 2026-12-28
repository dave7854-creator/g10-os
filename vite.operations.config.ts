import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import { fileURLToPath, URL } from 'node:url';
export default defineConfig({plugins:[react()],publicDir:false,resolve:{alias:{'@':fileURLToPath(new URL('./src',import.meta.url))}},build:{outDir:'dist-operations',rollupOptions:{input:fileURLToPath(new URL('./operations.html',import.meta.url))}}});
