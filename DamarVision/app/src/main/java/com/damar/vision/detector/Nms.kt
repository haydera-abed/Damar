package com.damar.vision.detector

/**
 * Greedy non-maximum suppression over [Candidates].
 *
 * Candidates are ordered by score with a single primitive sort (score bits and index packed into one
 * Long), so there is no boxing. Suppression is per class unless [classAgnostic] is set. Not
 * thread-safe; the scratch arrays are reused between calls.
 */
class Nms(
    var iouThreshold: Float = 0.45f,
    var maxDetections: Int = 100,
    var classAgnostic: Boolean = false,
    /** Only this many top-scoring candidates are considered, bounding the O(n * kept) cost. */
    var maxCandidates: Int = 3000,
) {
    private var keys = LongArray(256)
    private var kept = IntArray(128)

    /** Returns indices into [c] of the boxes that survive, best first. */
    fun run(c: Candidates): IntArray {
        val n = c.size
        if (n == 0) return IntArray(0)
        if (keys.size < n) keys = LongArray(n)
        for (i in 0 until n) {
            // Scores are non-negative, so their IEEE bits sort in the same order as their values.
            val bits = c.score[i].coerceAtLeast(0f).toRawBits().toLong()
            keys[i] = (bits shl 32) or i.toLong()
        }
        keys.sort(0, n)

        val limit = maxDetections.coerceAtLeast(1)
        if (kept.size < limit) kept = IntArray(limit)
        var keptCount = 0
        val considered = minOf(n, maxCandidates)

        var k = n - 1
        while (k >= n - considered && keptCount < limit) {
            val i = (keys[k] and 0xFFFFFFFFL).toInt()
            k--
            var suppressed = false
            for (j in 0 until keptCount) {
                val other = kept[j]
                if (!classAgnostic && c.classId[other] != c.classId[i]) continue
                if (iou(c, i, other) > iouThreshold) {
                    suppressed = true
                    break
                }
            }
            if (!suppressed) kept[keptCount++] = i
        }
        return kept.copyOf(keptCount)
    }

    companion object {
        fun iou(c: Candidates, a: Int, b: Int): Float {
            val ix1 = maxOf(c.x1[a], c.x1[b])
            val iy1 = maxOf(c.y1[a], c.y1[b])
            val ix2 = minOf(c.x2[a], c.x2[b])
            val iy2 = minOf(c.y2[a], c.y2[b])
            val iw = ix2 - ix1
            val ih = iy2 - iy1
            if (iw <= 0f || ih <= 0f) return 0f
            val inter = iw * ih
            val areaA = (c.x2[a] - c.x1[a]) * (c.y2[a] - c.y1[a])
            val areaB = (c.x2[b] - c.x1[b]) * (c.y2[b] - c.y1[b])
            val union = areaA + areaB - inter
            return if (union <= 0f) 0f else inter / union
        }
    }
}
