/**
 * @type {import('eslint').Linter.BaseConfig}
 */
module.exports = {
  extends: [
    'alloy',
    'alloy/react',
    'alloy/typescript',
    'plugin:react-hooks/recommended',
  ],
  settings: {
    react: {
      version: 'detect',
    },
  },
  rules: {
    'no-undef': 'off',
    '@typescript-eslint/consistent-type-assertions': 'off',
    '@typescript-eslint/no-invalid-void-type': 'off',
    '@typescript-eslint/no-inferrable-types': 'off',
    '@typescript-eslint/explicit-member-accessibility': 'off',
    'max-nested-callbacks': ['error', 5],
    eqeqeq: ['error', 'always', { null: 'ignore' }],
    'no-eq-null': 'off',
    'no-void': 'off',
    complexity: ['error', 30],
    'max-params': 'off',
    '@typescript-eslint/consistent-type-definitions': 'off',
  },
};
