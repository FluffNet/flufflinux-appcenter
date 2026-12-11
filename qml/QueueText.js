.pragma library
function position(job, rtl) {
    if (!job || Number(job.queueTotal || 0) <= 1) return ""
    const value = Number(job.queuePosition || 1).toLocaleString(Qt.locale(), 'f', 0)
        + "/" + Number(job.queueTotal).toLocaleString(Qt.locale(), 'f', 0)
    return rtl ? "\u2066" + value + "\u2069" : value
}
function pending(job, label, rtl) {
    const number = position(job, rtl)
    return label + (number ? " " + number : "")
}
