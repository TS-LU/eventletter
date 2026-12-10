module.exports = {
  darkMode: false, // or 'media' or 'class'
  content: ["./js/**/*.js", "./css/**/*.*css", "../lib/*_web/**/*.*ex", "../extra/**/*_web/**/*.*ex"],
  theme: {
    extend: {
      colors: {
        gray: {
          950: "#0F131A"
        },
        // Theme accent (ADR 0004): set as CSS custom properties by the layouts.
        emerald: Object.fromEntries(
          [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 950].map((shade) => [
            shade,
            `rgb(var(--accent-${shade}) / <alpha-value>)`
          ])
        )
      },
      textColor: {
        accent: "rgb(var(--accent-text) / <alpha-value>)"
      }
    }
  },
  plugins: [require("@tailwindcss/forms"), require("@tailwindcss/typography")]
}
