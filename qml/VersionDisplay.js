.pragma library
.import "ThemeColors.js" as ThemeColors

function escaped(value) {
    return String(value || "").trim().replace(/&/g, "&amp;").replace(/</g, "&lt;")
        .replace(/>/g, "&gt;").replace(/"/g, "&quot;")
}
function markup(row, darkMode, surfaceColor, textColor, refreshLabel, vertical) {
    const red = ThemeColors.readableText(Qt.color(darkMode ? "#ff4d57" : "#b80010"), [surfaceColor], textColor)
    const green = ThemeColors.readableText(Qt.color(darkMode ? "#36d66b" : "#087b30"), [surfaceColor], textColor)
    const oldVersion = escaped(row.oldVersion), newVersion = escaped(row.newVersion)
    const oldText = '<font color="' + red + '">' + oldVersion + '</font>'
    const newText = '<font color="' + green + '">' + newVersion + '</font>'
    if (!oldVersion && !newVersion) return ""
    if (!oldVersion) return newText + (row.refresh === true ? " (" + escaped(refreshLabel) + ")" : "")
    if (!newVersion) return oldText
    return oldVersion === newVersion
        ? newText + " (" + escaped(refreshLabel) + ")"
        : oldText + (vertical ? "<br/>↓<br/>" : " → ") + newText
}
