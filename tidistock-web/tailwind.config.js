/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: {
    extend: {
      fontFamily: {
        sans: ['"Plus Jakarta Sans"', '"Noto Sans Kannada"', 'system-ui', 'sans-serif'],
        kannada: ['"Noto Sans Kannada"', '"Plus Jakarta Sans"', 'system-ui', 'sans-serif'],
        mono: ['"JetBrains Mono"', 'ui-monospace', 'SFMono-Regular', 'monospace'],
      },
      colors: {
        navy: {
          950: '#070D19',
          900: '#0B1221',
          800: '#111C33',
          700: '#1B2A4A',
          600: '#273C66',
        },
        trust: {
          50: '#ECFDF5',
          100: '#D1FAE5',
          500: '#10B981',
          600: '#059669',
          700: '#047857',
        },
        gold: {
          50: '#FFFBEB',
          100: '#FEF3C7',
          400: '#FBBF24',
          500: '#F59E0B',
          600: '#D97706',
          700: '#B45309',
        },
      },
      boxShadow: {
        card: '0 1px 2px rgba(11, 18, 33, 0.04), 0 4px 16px rgba(11, 18, 33, 0.04)',
        elevated: '0 12px 32px -8px rgba(11, 18, 33, 0.14)',
        dock: '0 -6px 28px rgba(7, 13, 25, 0.24)',
      },
    },
  },
  plugins: [],
};
