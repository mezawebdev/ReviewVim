import vue from 'vue-eslint-parser'
import ts from '@typescript-eslint/parser'

export default [
  {
    files: ['**/*.ts', '**/*.vue'],
    languageOptions: { parser: ts },
    rules: { 'no-debugger': 'error' },
  },
  {
    files: ['**/*.vue'],
    languageOptions: { parser: vue, parserOptions: { parser: ts } },
  },
]
