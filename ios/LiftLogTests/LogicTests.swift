import XCTest
@testable import LiftLog

private struct S: SetLike {
    var isWarmup = false; var setCount = 1; var reps: Int? = nil; var weight: Double? = nil; var unit: WeightUnit = .lb
}

final class LogicTests: XCTestCase {
    func resolve(_ s: String) -> String? { Exercises.resolve(s, known: [], aliases: [:])?.name }

    func testSynonyms() {
        XCTAssertEqual(resolve("bench"), "Bench press")
        XCTAssertEqual(resolve("flat bench"), "Bench press")
        XCTAssertEqual(resolve("chest"), "Bench press")
        XCTAssertEqual(resolve("lats"), "Lat pulldown")
        XCTAssertEqual(resolve("chin-ups"), "Chin-ups")
        XCTAssertEqual(resolve("incline dumbbell"), "Incline dumbbell press")
        XCTAssertEqual(Exercises.defaultGroup(for: "Cable crossover"), .chest)
        XCTAssertEqual(resolve("tricep extension"), "Tricep extension")
        XCTAssertEqual(resolve("overhead tricep extension"), "Overhead tricep extension")
        XCTAssertEqual(resolve("rope pushdown"), "Rope pushdown")
        XCTAssertEqual(resolve("pushdowns"), "Tricep pushdown")
        XCTAssertEqual(resolve("skull crushers"), "Skull crushers")
        XCTAssertEqual(resolve("tris extention"), "Tricep extension")
        XCTAssertEqual(resolve("high to low fly"), "High-to-low cable fly")
        XCTAssertEqual(resolve("low to high cable fly"), "Low-to-high cable fly")
        // the person's own name wins for the same library exercise
        XCTAssertEqual(Exercises.resolve("concentration curls", known: ["Bicep concentration curl"], aliases: [:])?.name, "Bicep concentration curl")
        // not in the library: kept as said, never folded into something similar
        XCTAssertEqual(Exercises.resolve("zercher squat", known: ["Squat"], aliases: [:])?.name, "Zercher squat")
        XCTAssertEqual(Exercises.exact("cable  kickback", known: ["Tricep pushdown"]), "Cable kickback")
    }

    func testParserWarmupsAndWorkSets() {
        let items = OfflineParser.parse("I did 2 warm-up sets for bench press at 45 pounds each, and then I did my 3 work sets at 100 pounds each", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].exercise, "Bench press"); XCTAssertEqual(items[0].isWarmup, true); XCTAssertEqual(items[0].sets, 2); XCTAssertEqual(items[0].weight, 45)
        XCTAssertEqual(items[1].exercise, "Bench press"); XCTAssertEqual(items[1].isWarmup, false); XCTAssertEqual(items[1].sets, 3); XCTAssertEqual(items[1].weight, 100)
    }

    func testParserSetNumbersAndCommas() {
        let a = OfflineParser.parse("bench set 1 45 pounds, set 2 55, set 3 65", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(a.map(\.setNumber), [1, 2, 3]); XCTAssertEqual(a.map(\.weight), [45, 55, 65])
        let b = OfflineParser.parse("flat bench, 4 sets, 120 pounds", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(b.count, 1); XCTAssertEqual(b[0].sets, 4); XCTAssertEqual(b[0].weight, 120)
        let c = OfflineParser.parse("squats 3 sets of 8 at 225", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(c[0].exercise, "Squat"); XCTAssertEqual(c[0].reps, 8); XCTAssertEqual(c[0].weight, 225)
        let d = OfflineParser.parse("bench 100 for 10, 3 sets", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(d[0].weight, 100); XCTAssertEqual(d[0].reps, 10); XCTAssertEqual(d[0].sets, 3)
    }

    func testSummaryAndSuggest() {
        let es: [SetLike] = [S(isWarmup: true, setCount: 2, weight: 45), S(setCount: 3, reps: 12, weight: 125)]
        XCTAssertEqual(LiftLog.Progress.summary(es, words: true), "2 warm-up sets at 45 lb, then 3 work sets of 12 at 125 lb")
        XCTAssertEqual(LiftLog.Progress.compact(es), "3 sets · 125 lb × 12")
        XCTAssertEqual(LiftLog.Progress.suggest("Bench press", es, style: .auto), "You hit 12 reps, so try 130 lb for 8+.")
        XCTAssertEqual(LiftLog.Progress.suggest("Bench press", es, style: .reps), "Stay at 125 lb, aim for 13 reps.")
        XCTAssertEqual(LiftLog.Progress.suggest("Squat", es, style: .weight), "Try 135 lb for 3 sets of 12.")
        // Best set at the top of the range, others below: don't say "add weight at 10" after a 12-rep set.
        let mixed: [SetLike] = [S(reps: 12, weight: 90), S(reps: 9, weight: 90), S(reps: 10, weight: 90)]
        XCTAssertEqual(LiftLog.Progress.suggest("Tricep pushdown", mixed, style: .auto),
                       "Stay at 90 lb and get every set to 12 reps (your lowest was 9). Then add weight.")
        let steady: [SetLike] = [S(setCount: 3, reps: 9, weight: 90)]
        XCTAssertEqual(LiftLog.Progress.suggest("Tricep pushdown", steady, style: .auto), "Stay at 90 lb, aim for 10 reps. Add weight at 10.")
    }

    func testCompare() {
        let before: [SetLike] = [S(setCount: 3, reps: 8, weight: 100)]
        XCTAssertEqual(LiftLog.Progress.compare([S(setCount: 3, reps: 10, weight: 100)], before), "+2 reps")
        XCTAssertEqual(LiftLog.Progress.compare([S(setCount: 3, reps: 8, weight: 105)], before), "+5 lb")
        XCTAssertEqual(LiftLog.Progress.compare(before, before), "")
        // kg vs lb: 70 kg (≈154 lb) beats 145 lb.
        XCTAssertEqual(LiftLog.Progress.compare([S(setCount: 3, reps: 6, weight: 70, unit: .kg)], [S(setCount: 3, reps: 6, weight: 145)]), "+4 kg")
    }

    func testQuestionsGoToTheCoach() {
        XCTAssertTrue(LiftStore.isQuestion("what did I do on bench last time?"))
        XCTAssertTrue(LiftStore.isQuestion("how's my squat going"))
        XCTAssertTrue(LiftStore.isQuestion("should I add weight on rows"))
        XCTAssertFalse(LiftStore.isQuestion("bench 3 sets of 8 at 155"))
        XCTAssertFalse(LiftStore.isQuestion("stationary bike 50 minutes 10 km"))
    }

    func testSpokenNumbers() {
        XCTAssertEqual(OfflineParser.digits("bench one thirty five for eight"), "bench 135 for 8")
        XCTAssertEqual(OfflineParser.digits("three sets of ten at twenty five"), "3 sets of 10 at 25")
        XCTAssertEqual(OfflineParser.digits("squat two twenty five for five"), "squat 225 for 5")
        XCTAssertEqual(OfflineParser.digits("one oh five for ten"), "105 for 10")
        XCTAssertEqual(OfflineParser.digits("one hundred and five for ten"), "105 for 10")
        XCTAssertEqual(OfflineParser.digits("10 reps at 135"), "10 reps at 135")
        XCTAssertEqual(OfflineParser.digits("one leg press 90 for 10"), "one leg press 90 for 10")
        XCTAssertEqual(OfflineParser.digits("one arm row fifty for ten"), "one arm row 50 for 10")
        let a = OfflineParser.parse("bench press one thirty five for eight", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(a.first?.weight, 135); XCTAssertEqual(a.first?.reps, 8)
    }

    func testDictationNumbers() {
        XCTAssertEqual(OfflineParser.normalize("Bench 1:35 for 8"), "Bench 135 for 8")
        XCTAssertEqual(OfflineParser.normalize("bench 1 35 for 8"), "bench 135 for 8")
        XCTAssertEqual(OfflineParser.normalize("Rowing 2,000 meters"), "Rowing 2000 meters")
        XCTAssertEqual(OfflineParser.normalize("hammer curls 30’s for 10"), "hammer curls 30 for 10")
        XCTAssertEqual(OfflineParser.normalize("Treadmill 1:30 minutes"), "Treadmill 1.5 minutes")
        XCTAssertEqual(OfflineParser.normalize("plank 1:30"), "plank 1.5 minutes")
        XCTAssertEqual(OfflineParser.fixHeard("Squat 95 pounds 10 wraps walnut set"), "Squat 95 pounds 10 reps warm up set")
        XCTAssertEqual(OfflineParser.fixHeard("curls 30 for eight raps"), "curls 30 for eight reps")
        XCTAssertEqual(OfflineParser.fixHeard("bench wraps"), "bench wraps")   // no number before it: left alone
        XCTAssertEqual(OfflineParser.fixHeard("squat 3 sex of 10 at 225"), "squat 3 sets of 10 at 225")
        XCTAssertEqual(OfflineParser.fixHeard("bench 135 pounce for 8"), "bench 135 pounds for 8")
        XCTAssertEqual(OfflineParser.normalize("bike 1:15:00"), "bike 75 minutes")
        XCTAssertEqual(OfflineParser.normalize("curls 2 30s for 10"), "curls 2 30 for 10")
        XCTAssertEqual(OfflineParser.normalize("bench 62,5 for 8"), "bench 62.5 for 8")
        let p = OfflineParser.parse("plank 1:30", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(p.first?.minutes, 1.5); XCTAssertNil(p.first?.weight)
        let r = OfflineParser.parse("rest 1:30 then bench 135 for 8", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(r.map(\.weight), [135]); XCTAssertEqual(r.map(\.reps), [8])
        XCTAssertEqual(OfflineParser.normalize("bench set 1 45 pounds"), "bench set 1 45 pounds")
        let a = OfflineParser.parse("Bench 1:35 for 8", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(a.first?.weight, 135); XCTAssertEqual(a.first?.reps, 8)
        let b = OfflineParser.parse("bench 2 plates for 5", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(b.first?.weight, 225); XCTAssertEqual(b.first?.reps, 5)
        let c = OfflineParser.parse("rowing 2000 meters", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(c.first?.distance, 2); XCTAssertEqual(c.first?.distanceUnit, "km")
        let d = OfflineParser.parse("135 for 7", defaultUnit: .lb, resolve: resolve)
        XCTAssertNil(d.first?.exercise); XCTAssertEqual(d.first?.weight, 135); XCTAssertEqual(d.first?.reps, 7)
    }

    func testCardioAndShorthand() {
        let a = OfflineParser.parse("stationary bike 50 minutes 10 km", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(a.count, 1); XCTAssertEqual(a[0].minutes, 50); XCTAssertEqual(a[0].distance, 10); XCTAssertNil(a[0].weight)
        let b = OfflineParser.parse("treadmill 30 minutes", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(b[0].minutes, 30); XCTAssertNil(b[0].weight)
        let c = OfflineParser.parse("squat 135 x 8 x 3", defaultUnit: .lb, resolve: resolve)
        XCTAssertEqual(c[0].weight, 135); XCTAssertEqual(c[0].reps, 8); XCTAssertEqual(c[0].sets, 3)
        XCTAssertNotNil(LiftStore.rangeProblem(LoggedItem(exercise: "Bench press", sets: 135, reps: 8)))
        XCTAssertNil(LiftStore.rangeProblem(LoggedItem(exercise: "Bench press", sets: 3, reps: 8, weight: 135, unit: .lb)))
    }
}
