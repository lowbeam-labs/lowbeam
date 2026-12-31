import Testing

@testable import StatusLineKit

struct NearestTests {
    @Test(
        "The closest one counts, wherever it stands, if it is not as far away as allowed",
        arguments: [
            ([0, 10, 25], 14, 1), ([10, 16], 14, 1), ([16, 10], 14, 0), ([10], 15, nil), ([10], 5, nil),
            ([10], 14.9, 0), ([-.infinity], 14, nil), ([], 14, nil),
        ] as [([Double], Double, Int?)])
    func nearest(values: [Double], value: Double, expected: Int?) {
        #expect(values.nearest(to: value, within: 5) == expected)
    }
}
