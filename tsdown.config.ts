import { defineConfig } from 'tsdown'

export default defineConfig({
  entry: {
    index: 'src/index.ts',
  },
  outDir: 'lib',
  format: ['esm'],
  platform: 'node',
  target: 'node22',
  fixedExtension: false,
  dts: false,
  clean: false,
  deps: {
    neverBundle: [
      /^node:/,
      /^@deepseek-ai\//,
      'yaml',
    ],
  },
})
