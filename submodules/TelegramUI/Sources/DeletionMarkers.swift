/// Only indices from the current history window are retained, never messages or media.
struct DeletionMarkers<Index: Comparable & Hashable> {
    private var candidates: Set<Index> = []
    private var markers: Set<Index> = []

    mutating func update(eligible: Set<Index>, present: Set<Index>, hasEarlier: Bool, hasLater: Bool,
                         confirmed: ([Index]) -> [Index]) -> [Index] {
        let missing = self.candidates.subtracting(present)
        self.candidates = eligible
        guard let lower = present.min(), let upper = present.max() else {
            self.markers.removeAll()
            return []
        }
        if !missing.isEmpty {
            self.markers.formUnion(missing.intersection(confirmed(Array(missing))))
        }
        self.markers = self.markers.filter { index in
            !present.contains(index) && (!hasEarlier || lower < index) && (!hasLater || index < upper)
        }
        // A long-running open chat should not accumulate an unbounded deletion log.
        if self.markers.count > 64 {
            self.markers = Set(self.markers.sorted().suffix(64))
        }
        return self.markers.sorted()
    }
}
