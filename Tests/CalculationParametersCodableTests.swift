//
//  CalculationParametersCodableTests.swift
//  Adhan
//
//  Copyright © 2018 Batoul Apps. All rights reserved.
//

import XCTest
@testable import Adhan

class CalculationParametersCodableTests: XCTestCase {

    private let muslimWorldLeagueJSONWrittenBy140 = """
        "adjustments":{"asr":0,"dhuhr":0,"fajr":0,"isha":0,"maghrib":0,"sunrise":0},\
        "fajrAngle":18,"ishaAngle":17,"ishaInterval":0,"madhab":1,"method":"muslimWorldLeague",\
        "methodAdjustments":{"asr":0,"dhuhr":1,"fajr":0,"isha":0,"maghrib":0,"sunrise":0},\
        "rounding":"nearest","shafaq":"general"
        """

    private func decode(_ json: String, addingKeys extraKeys: String = "") throws -> CalculationParameters {
        let data = Data(("{" + json + extraKeys + "}").utf8)
        return try JSONDecoder().decode(CalculationParameters.self, from: data)
    }

    func testDecodesJSONWrittenBeforePolarCircleResolutionAndHourAngleCorrectionExisted() throws {
        let params = try decode(muslimWorldLeagueJSONWrittenBy140)
        XCTAssertEqual(params, CalculationMethod.muslimWorldLeague.params)
        XCTAssertEqual(params.polarCircleResolution, .aqrabBalad)
        XCTAssertEqual(params.hourAngleCorrection, .iterative)
    }

    func testDecodesJSONWrittenWithPolarCircleResolutionButNoHourAngleCorrection() throws {
        let params = try decode(muslimWorldLeagueJSONWrittenBy140, addingKeys: ",\"polarCircleResolution\":\"aqrabYaum\"")
        var expected = CalculationMethod.muslimWorldLeague.params
        expected.polarCircleResolution = .aqrabYaum
        XCTAssertEqual(params, expected)
        XCTAssertEqual(params.hourAngleCorrection, .iterative)
    }

    func testDecodesJSONWrittenWithBothKeys() throws {
        let params = try decode(muslimWorldLeagueJSONWrittenBy140, addingKeys: ",\"polarCircleResolution\":\"unresolved\",\"hourAngleCorrection\":\"singlePass\"")
        var expected = CalculationMethod.muslimWorldLeague.params
        expected.polarCircleResolution = .unresolved
        expected.hourAngleCorrection = .singlePass
        XCTAssertEqual(params, expected)
    }

    func testDecodesJSONWrittenBeforeMalaysiaZoneExisted() throws {
        let params = try decode(muslimWorldLeagueJSONWrittenBy140, addingKeys: ",\"polarCircleResolution\":\"aqrabBalad\",\"hourAngleCorrection\":\"iterative\"")
        XCTAssertEqual(params, CalculationMethod.muslimWorldLeague.params)
        XCTAssertNil(params.malaysiaZone)
    }

    func testMalaysiaZoneRoundTripsAndIsOmittedWhenNil() throws {
        var params = CalculationMethod.malaysiaOfficial.params
        params.malaysiaZone = "WLY01"
        let data = try JSONEncoder().encode(params)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["malaysiaZone"] as? String, "WLY01")
        XCTAssertEqual(try JSONDecoder().decode(CalculationParameters.self, from: data), params)
        let withoutZone = try JSONEncoder().encode(CalculationMethod.malaysiaOfficial.params)
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: withoutZone) as? [String: Any])
        XCTAssertNil(plain["malaysiaZone"])
    }

    func testDecodesJSONWrittenBeforeCivilOffsetExisted() throws {
        let params = try decode(muslimWorldLeagueJSONWrittenBy140)
        XCTAssertEqual(params, CalculationMethod.muslimWorldLeague.params)
        XCTAssertNil(params.civilOffset)
    }

    func testCivilOffsetRoundTripsAndIsOmittedWhenNil() throws {
        var params = CalculationMethod.muslimWorldLeague.params
        params.civilOffset = 49500
        XCTAssertNotEqual(params, CalculationMethod.muslimWorldLeague.params)
        let data = try JSONEncoder().encode(params)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["civilOffset"] as? Double, 49500)
        XCTAssertEqual(try JSONDecoder().decode(CalculationParameters.self, from: data), params)
        let withoutOffset = try JSONEncoder().encode(CalculationMethod.muslimWorldLeague.params)
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: withoutOffset) as? [String: Any])
        XCTAssertNil(plain["civilOffset"])
    }

    func testEncodingWritesBothKeysAndRoundTrips() throws {
        var params = CalculationMethod.muslimWorldLeague.params
        params.polarCircleResolution = .unresolved
        params.hourAngleCorrection = .singlePass
        let data = try JSONEncoder().encode(params)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["polarCircleResolution"] as? String, "unresolved")
        XCTAssertEqual(object["hourAngleCorrection"] as? String, "singlePass")
        XCTAssertEqual(try JSONDecoder().decode(CalculationParameters.self, from: data), params)
    }
}
