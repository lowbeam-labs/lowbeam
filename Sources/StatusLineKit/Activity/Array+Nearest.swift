extension [Double] {
    /// Where the one is that is closest to this value and not as far away as `distance`. The first one that is close
    /// enough would not do: when two are, a value that varies a little would find now this and now that.
    func nearest(to value: Double, within distance: Double) -> Int? {
        indices.filter { abs(self[$0] - value) < distance }.min { abs(self[$0] - value) < abs(self[$1] - value) }
    }
}
