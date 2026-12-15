import { resolve } from "node:path";
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

export default defineConfig({
  root: resolve(__dirname, "frontend"),
  plugins: [react(), tailwindcss()],
  resolve: {
    alias: {
      "@": resolve(__dirname, "frontend/src"),
    },
  },
  clearScreen: false,
  server: {
    port: 1420,
    strictPort: true,
  },
  build: {
    outDir: resolve(__dirname, "dist"),
    emptyOutDir: true,
    target: ["es2022", "chrome105", "safari15"],
    rollupOptions: {
      input: {
        main: resolve(__dirname, "frontend/index.html"),
        overlay: resolve(__dirname, "frontend/overlay.html"),
      },
    },
  },
});
