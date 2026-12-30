import XCTest
@testable import Adhan

class CivilOffsetTests: XCTestCase {
    private struct Vector: Decodable {
        let place: String
        let latitude: Double
        let longitude: Double
        let date: String
        let civilOffsetSeconds: TimeInterval
        let expected: [String: Date]

        var coordinates: Coordinates {
            return Coordinates(latitude: latitude, longitude: longitude)
        }

        var label: String {
            return "\(place) on \(date)"
        }
    }

    private struct Vectors: Decodable {
        let cases: [Vector]
    }

    private let day: TimeInterval = 86400
    private let hour: TimeInterval = 3600
    private let tolerance: TimeInterval = 30
    private let asrTolerance: TimeInterval = 180
    private let dayLengthTolerance: TimeInterval = 300

    private let prayers: [(name: String, prayer: Prayer)] = [
        ("fajr", .fajr), ("sunrise", .sunrise), ("dhuhr", .dhuhr), ("asr", .asr), ("maghrib", .maghrib), ("isha", .isha),
    ]

    private func vectors() throws -> [Vector] {
        let path = "Resources/civil_offset/vectors.json"
        var url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent(path)
        if let bundled = Bundle.module.resourceURL?.appendingPathComponent(path),
            FileManager.default.fileExists(atPath: bundled.path) {
            url = bundled
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Vectors.self, from: Data(contentsOf: url)).cases
    }

    private func parameters(_ correction: HourAngleCorrection, civilOffset: TimeInterval? = nil) -> CalculationParameters {
        var parameters = CalculationParameters(fajrAngle: 18, ishaAngle: 17)
        parameters.highLatitudeRule = .middleOfTheNight
        parameters.rounding = .none
        parameters.hourAngleCorrection = correction
        parameters.civilOffset = civilOffset
        return parameters
    }

    private func components(_ label: String) -> DateComponents {
        let parts = label.split(separator: "-").compactMap { Int($0) }
        return DateComponents(year: parts[0], month: parts[1], day: parts[2])
    }

    private func localDate(_ time: Date, civilOffset: TimeInterval) -> String {
        let parts = Calendar.gregorianUTC.dateComponents([.year, .month, .day], from: time.addingTimeInterval(civilOffset))
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func times(_ vector: Vector, _ correction: HourAngleCorrection) throws -> PrayerTimes {
        return try XCTUnwrap(PrayerTimes(coordinates: vector.coordinates, date: components(vector.date),
                                         calculationParameters: parameters(correction, civilOffset: vector.civilOffsetSeconds)), vector.label)
    }

    private func six(_ times: PrayerTimes) -> [Date] {
        return prayers.map { times.time(for: $0.prayer) }
    }

    func testGivesTheNOAATimesOfTheLocalDate() throws {
        let cases = try vectors()
        XCTAssertEqual(cases.count, 36)
        for correction in HourAngleCorrection.allCases {
            for vector in cases {
                let times = try times(vector, correction)
                for (name, prayer) in prayers {
                    let expected = try XCTUnwrap(vector.expected[name])
                    XCTAssertEqual(times.time(for: prayer).timeIntervalSince(expected), 0, accuracy: prayer == .asr ? asrTolerance : tolerance,
                                   "\(correction) \(vector.label) \(name)")
                }
                XCTAssertEqual(localDate(times.dhuhr, civilOffset: vector.civilOffsetSeconds), vector.date, "\(correction) \(vector.place)")
                XCTAssertLessThan(times.fajr, times.sunrise, "\(correction) \(vector.label)")
            }
        }
    }

    func testConsecutiveDatesAre24HoursApartWithOneNightBetween() throws {
        let cases = try vectors()
        for correction in HourAngleCorrection.allCases {
            var pairs = 0
            for (first, second) in zip(cases, cases.dropFirst()) where first.place == second.place {
                let firstDay = try XCTUnwrap(Calendar.gregorianUTC.date(from: components(first.date)))
                let secondDay = try XCTUnwrap(Calendar.gregorianUTC.date(from: components(second.date)))
                guard secondDay.timeIntervalSince(firstDay) == day else {
                    continue
                }
                pairs += 1
                let today = try times(first, correction)
                let tomorrow = try times(second, correction)
                for (name, prayer) in prayers {
                    XCTAssertEqual(tomorrow.time(for: prayer).timeIntervalSince(today.time(for: prayer)), day, accuracy: dayLengthTolerance,
                                   "\(correction) \(second.label) \(name)")
                }
                let sunnah = try XCTUnwrap(SunnahTimes(from: today))
                XCTAssertGreaterThan(sunnah.middleOfTheNight, today.isha, "\(correction) \(first.label)")
                XCTAssertLessThan(sunnah.lastThirdOfTheNight, tomorrow.fajr, "\(correction) \(first.label)")
            }
            XCTAssertEqual(pairs, 13)
        }
    }

    func testOrdinaryPlacesAndAClockFarFromThePlaceDoNotChange() throws {
        let places: [(String, Coordinates, [Double])] = [
            ("Honolulu", Coordinates(latitude: 21.3069, longitude: -157.8583), [-10]),
            ("Auckland", Coordinates(latitude: -36.8485, longitude: 174.7633), [12, 13]),
            ("London", Coordinates(latitude: 51.5074, longitude: -0.1278), [0, 1]),
            ("Western China", Coordinates(latitude: 39.7, longitude: 73.5), [8]),
            ("New York", Coordinates(latitude: 40.7128, longitude: -74.0060), [-5, -4, 9]),
        ]
        let calendar = Calendar.gregorianUTC
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        for correction in HourAngleCorrection.allCases {
            for (place, coordinates, offsets) in places {
                for index in 0..<365 {
                    let date = calendar.dateComponents([.year, .month, .day], from: start.addingTimeInterval(Double(index) * day))
                    let unset = six(try XCTUnwrap(PrayerTimes(coordinates: coordinates, date: date, calculationParameters: parameters(correction))))
                    for hours in offsets {
                        let set = try XCTUnwrap(PrayerTimes(coordinates: coordinates, date: date, calculationParameters: parameters(correction, civilOffset: hours * hour)))
                        XCTAssertEqual(six(set), unset, "\(correction) \(place) at \(hours) h, day \(index)")
                    }
                }
            }
        }
    }

    func testPolarCircleResolutionKeepsTheLocalDateOfAPolarNight() throws {
        for correction in HourAngleCorrection.allCases {
            for resolution in [PolarCircleResolution.aqrabBalad, .aqrabYaum] {
                var parameters = parameters(correction, civilOffset: 12 * hour)
                parameters.polarCircleResolution = resolution
                let times = try XCTUnwrap(PrayerTimes(coordinates: Coordinates(latitude: 71.2, longitude: -179.5),
                                                      date: DateComponents(year: 2026, month: 12, day: 21), calculationParameters: parameters))
                XCTAssertEqual(localDate(times.dhuhr, civilOffset: 12 * hour), "2026-12-21", "\(correction) \(resolution)")
            }
        }
    }

    func testLocalNoonNeedsAClockWithin4HoursOfTheLongitude() {
        let cases: [(TimeInterval, Double, Double?)] = [
            (14399, 0, 0.5 - 14399.0 / 86400),
            (14400, 0, 0.5 - 14400.0 / 86400),
            (14401, 0, nil),
            (-14399, 0, 0.5 + 14399.0 / 86400),
            (-14400, 0, 0.5 + 14400.0 / 86400),
            (-14401, 0, nil),
            (-34201, 157.5, 0.5 + 34201.0 / 86400),
            (-34200, 157.5, 0.5 + 34200.0 / 86400),
            (-34199, 157.5, nil),
            (45, 0, 0.5 - 45.0 / 86400),
            (86399, 0, 0.5 - 86399.0 / 86400),
            (86400, 0, nil),
            (-86400, 0, nil),
            (864000, 0, nil),
            (.infinity, 0, nil),
            (.nan, 0, nil),
        ]
        for (seconds, longitude, noon) in cases {
            XCTAssertEqual(Astronomical.civilNoon(civilOffset: seconds, longitude: Angle(longitude)), noon, "\(seconds) s at \(longitude)")
        }
        XCTAssertNil(Astronomical.civilNoon(civilOffset: nil, longitude: 0))
    }
}
