import QtQuick

QtObject {
    id: queue
    property var jobs: []
    property bool groupExtensions: false
    readonly property var displayJobs: !groupExtensions ? jobs : jobs.filter(job=>job.action !== "update" || !String(job.flatpakRef || "").startsWith("runtime/"))
    readonly property int displayActiveCount: displayJobs.filter(job=>job.active === true).length
    // Equality of this scalar suppresses model reconciliation on progress-only
    // updates. Indices are numeric backend identities, not translated labels.
    readonly property string membership: jobs.map(job => job.index).join(",")
    readonly property var jobsByIndex: {
        const indexed = {}
        for (const job of jobs) indexed[job.index] = job
        return indexed
    }
    property bool completionSeen: false
    readonly property bool hasError: jobs.some(function(job) { return job.failed === true })
    readonly property bool buttonVisible: jobs.length > 0
    readonly property int allActiveCount: jobs.filter(function(job) { return job.active === true }).length
    readonly property int activeCount: displayActiveCount
    readonly property var currentJobs: displayJobs.filter(function(job) { return job.active === true })
    readonly property int runningCount: currentJobs.filter(function(job) { return job.queued !== true }).length
    readonly property int currentBatch: Math.max(0, ...jobs.map(job => Number(job.queueBatch || 0)))
    readonly property var batchJobs: displayJobs.filter(job => Number(job.queueBatch || 0) === currentBatch)
    // Finished items stay in this batch's denominator. Averaging only active
    // jobs made the toolbar jump backwards every time an app completed.
    readonly property real progress: batchJobs.length ? batchJobs.reduce(function(total, job) {
        return total + (job.active ? Math.max(0, Math.min(0.99, Number(job.progress || 0))) : 1)
    }, 0) / batchJobs.length : 0
    onAllActiveCountChanged: if (allActiveCount > 0) completionSeen = false

    function markViewed() {
        if (jobs.length && allActiveCount === 0) completionSeen = true
    }

}
