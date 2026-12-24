#if DEBUG
import Foundation

/// 撮影モードのルートプラン (`/route/**`) の見本。○△× を入れる・取り消す・予定に入れるを試せるよう、
/// 書き込みは手元の状態に反映してサーバーと同じ形で返す。wire は camelCase。
enum ScreenshotRouteFixtures {
    private struct Unit {
        let id: String
        let chapter: String
        let title: String
        let pages: (Int, Int)
        let problems: (Int, Int)
    }

    private struct Workbook {
        let id: String
        let title: String
        let subject: String
        let publisher: String?
        let units: [Unit]
    }

    private struct Attempt {
        let id: String
        let workbookId: String
        let no: Int
        let result: String
        let on: String
        let batchId: String
        let createdAt: String
    }

    private struct Goal {
        let id: String
        /// 今週から何週先か。nil はテストの後
        let week: Int?
        let workbookId: String?
        let unitId: String?
        let text: String
        let confirmed: Bool
        var kind = "master"
    }

    private struct Scheduled {
        let goalId: String
        let taskId: String
        let mode: String
        let date: String
        var problemStart: Int?
        var problemEnd: Int?
    }

    private static let workbooks: [Workbook] = [
        Workbook(id: "wb-4step", title: "4STEP 数学II", subject: "数学", publisher: "数研出版", units: [
            Unit(id: "u-line", chapter: "第3章 図形と方程式", title: "点と直線", pages: (54, 59), problems: (480, 499)),
            Unit(id: "u-circle", chapter: "第3章 図形と方程式", title: "円の方程式", pages: (60, 63), problems: (500, 519)),
            Unit(id: "u-circle-line", chapter: "第3章 図形と方程式", title: "円と直線", pages: (64, 67), problems: (520, 534)),
            Unit(id: "u-locus", chapter: "第3章 図形と方程式", title: "軌跡と領域", pages: (68, 73), problems: (535, 552)),
            Unit(id: "u-angle", chapter: "第4章 三角関数", title: "一般角と弧度法", pages: (76, 79), problems: (553, 570)),
            Unit(id: "u-trig", chapter: "第4章 三角関数", title: "三角関数の性質", pages: (80, 85), problems: (571, 590)),
            Unit(id: "u-exp", chapter: "第5章 指数関数と対数関数", title: "指数の拡張", pages: (92, 95), problems: (591, 605)),
        ]),
        Workbook(id: "wb-nextage", title: "Next Stage 英文法", subject: "英語", publisher: "桐原書店", units: [
            Unit(id: "u-tense", chapter: "第1章 文法", title: "時制", pages: (8, 15), problems: (1, 40)),
            Unit(id: "u-perfect", chapter: "第1章 文法", title: "完了形", pages: (16, 23), problems: (41, 75)),
            Unit(id: "u-modal", chapter: "第1章 文法", title: "助動詞", pages: (24, 31), problems: (76, 110)),
        ]),
    ]

    private static let goals: [Goal] = [
        Goal(id: "g-circle", week: 0, workbookId: "wb-4step", unitId: "u-circle", text: "4STEP 円の方程式を全問○にする", confirmed: true),
        Goal(id: "g-tense", week: 0, workbookId: "wb-nextage", unitId: "u-tense", text: "Next Stage 時制を1周する", confirmed: true, kind: "lap"),
        Goal(id: "g-retry", week: 0, workbookId: nil, unitId: nil, text: "前回のテストの直しを解き直す", confirmed: true),
        Goal(id: "g-circle-line", week: 1, workbookId: "wb-4step", unitId: "u-circle-line", text: "4STEP 円と直線を全問○にする", confirmed: true),
        Goal(id: "g-perfect", week: 1, workbookId: "wb-nextage", unitId: "u-perfect", text: "Next Stage 完了形を全問○にする", confirmed: true),
        Goal(id: "g-locus", week: 2, workbookId: "wb-4step", unitId: "u-locus", text: "4STEP 軌跡と領域を全問○にする", confirmed: false),
        Goal(id: "g-angle", week: 3, workbookId: "wb-4step", unitId: "u-angle", text: "4STEP 一般角と弧度法を全問○にする", confirmed: false),
        Goal(id: "g-modal", week: 3, workbookId: "wb-nextage", unitId: "u-modal", text: "Next Stage 助動詞を全問○にする", confirmed: false),
        Goal(id: "g-exp", week: nil, workbookId: "wb-4step", unitId: "u-exp", text: "4STEP 指数の拡張を全問○にする", confirmed: false),
    ]

    private static var attempts: [Attempt] = seedAttempts()
    private static var scheduled: [Scheduled] = [
        Scheduled(goalId: "g-circle", taskId: "task-circle-1", mode: "on", date: JSTDate.todayString(),
                  problemStart: 515, problemEnd: 519),
        Scheduled(goalId: "g-tense", taskId: "task-tense-1", mode: "by", date: JSTDate.todayString(offsetDays: 3),
                  problemStart: 25, problemEnd: 29),
    ]
    private static var serial = 0

    // MARK: - Routing

    static func response(method: String, path: String, body: [String: Any]?) -> Any? {
        switch (method, path) {
        case ("GET", "/route"): return overview
        case ("GET", "/route/catalog"): return catalog
        case ("POST", "/route/workbooks"): return ["workbookId": body?["workbookId"] as? String ?? "wb-4step"]
        case ("POST", "/route/toc"): return tocDraft
        default: break
        }
        let parts = path.split(separator: "/").map(String.init)
        // ["route", "workbooks", id, "attempts"]
        if parts.count == 3, parts[1] == "workbooks", method == "GET" { return detail(parts[2]) }
        if parts.count == 4, parts[1] == "workbooks", parts[3] == "attempts", method == "POST" {
            return record(workbookId: parts[2], body: body ?? [:])
        }
        if parts.count == 3, parts[1] == "attempts", method == "DELETE" {
            let before = attempts.count
            attempts.removeAll { $0.batchId == parts[2] }
            return ["count": before - attempts.count]
        }
        if parts.count == 4, parts[1] == "goals", parts[3] == "schedule", method == "POST" {
            let taskId = "task-\(next())"
            scheduled.append(Scheduled(goalId: parts[2], taskId: taskId,
                                       mode: body?["mode"] as? String ?? "on",
                                       date: body?["date"] as? String ?? JSTDate.todayString(),
                                       problemStart: body?["problemStart"] as? Int,
                                       problemEnd: body?["problemEnd"] as? Int))
            return ["taskId": taskId]
        }
        return parts.first == "route" ? [String: Any]() : nil
    }

    // MARK: - 読み出し

    private static var thisWeek: String {
        let today = JSTDate.date(from: JSTDate.todayString()) ?? Date()
        let weekday = JSTDate.calendar.component(.weekday, from: today) // 1 = 日曜
        let offset = (weekday + 5) % 7
        return JSTDate.todayString(offsetDays: -offset)
    }

    private static var overview: [String: Any] {
        let wbs = workbooks.map { summary($0) }
        let testDate = JSTDate.todayString(offsetDays: 60)
        return [
            "planStyle": "route",
            "today": JSTDate.todayString(),
            "thisWeek": thisWeek,
            "plan": [
                "id": "plan-route-1",
                "title": "学年末テストまでのルート",
                "test": ["id": "test-1", "title": "学年末テスト", "date": testDate, "endDate": NSNull(),
                         "dateLabel": "2月下旬ごろ", "dateLatest": RouteDate.addDays(testDate, 6)],
                "rangeUnitIds": NSNull(),
                "goals": goals.enumerated().map { i, g in goalJSON(g, sortOrder: i) },
            ] as [String: Any],
            "workbooks": wbs,
            "flagged": workbooks.flatMap { wb in
                wb.units.flatMap { u in
                    numbers(u).filter { problem(wb.id, $0).flagged }.map { no -> [String: Any] in
                        ["workbookId": wb.id, "workbookTitle": wb.title, "unitId": u.id, "unitTitle": u.title, "no": no]
                    }
                }
            },
        ]
    }

    private static func goalJSON(_ g: Goal, sortOrder: Int) -> [String: Any] {
        let unit = workbooks.first { $0.id == g.workbookId }?.units.first { $0.id == g.unitId }
        let progress: Any = unit.map { u -> [String: Any] in
            var json = progressJSON(problems(g.workbookId!, u))
            // 見本の 1 周目標は記録より前に立てたことにして、一度でも解いた問題を進みに数える
            if g.kind == "lap" { json["remaining"] = json["untouched"] }
            return json
        } ?? NSNull()
        return [
            "id": g.id,
            "weekStart": g.week.map { RouteDate.addDays(thisWeek, $0 * 7) } ?? NSNull(),
            "afterTest": g.week == nil,
            "workbookId": g.workbookId ?? NSNull(),
            "unitId": g.unitId ?? NSNull(),
            "text": g.text,
            "kind": g.kind,
            "confirmed": g.confirmed,
            "sortOrder": sortOrder,
            "review": NSNull(),
            "progress": progress,
            "scheduled": scheduled.filter { $0.goalId == g.id }.map {
                ["taskId": $0.taskId, "mode": $0.mode, "date": $0.date, "status": "pending",
                 "problemStart": $0.problemStart ?? NSNull(), "problemEnd": $0.problemEnd ?? NSNull()] as [String: Any]
            },
            "openProblems": unit.map { openProblems(g, $0) } ?? NSNull(),
        ]
    }

    /// 残りの問題のうち、範囲つきの予定に入っていない番号。見本の予定はどれも終わっていない
    private static func openProblems(_ g: Goal, _ u: Unit) -> [Int] {
        let ranges = scheduled.filter { $0.goalId == g.id }.compactMap { s -> ClosedRange<Int>? in
            guard let a = s.problemStart else { return nil }
            return a...(s.problemEnd ?? a)
        }
        return problems(g.workbookId!, u)
            .filter { g.kind == "lap" ? $0.attempts.isEmpty : $0.latest != "correct" }
            .map(\.no)
            .filter { no in !ranges.contains { $0.contains(no) } }
    }

    private static func detail(_ id: String) -> [String: Any] {
        let wb = workbooks.first { $0.id == id } ?? workbooks[0]
        var json = summary(wb)
        json["units"] = wb.units.enumerated().map { i, u -> [String: Any] in
            var unit = unitJSON(wb, u, sortOrder: i)
            unit["problems"] = problems(wb.id, u).map(\.json)
            return unit
        }
        let rows = attempts.filter { $0.workbookId == wb.id }
        let batches = Dictionary(grouping: rows, by: \.batchId).map { batchId, list -> [String: Any] in
            let sorted = list.sorted { $0.no < $1.no }
            let first = sorted.first!.no, last = sorted.last!.no
            return ["batchId": batchId, "on": sorted[0].on,
                    "label": first == last ? "\(first)" : "\(first)〜\(last)",
                    "marks": sorted.map { mark($0.result) }.joined(),
                    "createdAt": sorted.map(\.createdAt).max()!]
        }
        json["recentBatches"] = Array(batches.sorted { ($0["createdAt"] as! String) > ($1["createdAt"] as! String) }.prefix(5))
        return json
    }

    private static func summary(_ wb: Workbook) -> [String: Any] {
        let all = wb.units.flatMap { problems(wb.id, $0) }
        return ["id": wb.id, "title": wb.title, "subject": wb.subject, "publisher": wb.publisher ?? NSNull(),
                "units": wb.units.enumerated().map { i, u in unitJSON(wb, u, sortOrder: i) },
                "progress": progressJSON(all), "sharedCount": 3, "canEdit": false]
    }

    private static func unitJSON(_ wb: Workbook, _ u: Unit, sortOrder: Int) -> [String: Any] {
        ["id": u.id, "sortOrder": sortOrder, "chapter": u.chapter, "title": u.title,
         "pageStart": u.pages.0, "pageEnd": u.pages.1,
         "problemStart": u.problems.0, "problemEnd": u.problems.1,
         "progress": progressJSON(problems(wb.id, u)), "inRange": NSNull()]
    }

    private struct Problem {
        let no: Int
        let attempts: [Attempt]
        var latest: String? { attempts.last?.result }
        var flagged: Bool { attempts.count >= 3 && attempts.suffix(3).allSatisfy { $0.result == "wrong" } }

        var json: [String: Any] {
            ["no": no,
             "attempts": attempts.map { ["id": $0.id, "result": $0.result, "on": $0.on, "batchId": $0.batchId] },
             "latest": latest ?? NSNull(),
             "flagged": flagged]
        }
    }

    private static func numbers(_ u: Unit) -> [Int] { Array(u.problems.0...u.problems.1) }

    private static func problem(_ workbookId: String, _ no: Int) -> Problem {
        Problem(no: no, attempts: attempts
            .filter { $0.workbookId == workbookId && $0.no == no }
            .sorted { ($0.on, $0.createdAt) < ($1.on, $1.createdAt) })
    }

    private static func problems(_ workbookId: String, _ u: Unit) -> [Problem] {
        numbers(u).map { problem(workbookId, $0) }
    }

    private static func progressJSON(_ list: [Problem]) -> [String: Any] {
        let correct = list.filter { $0.latest == "correct" }.count
        let unsure = list.filter { $0.latest == "unsure" }.count
        let wrong = list.filter { $0.latest == "wrong" }.count
        let untouched = list.filter { $0.latest == nil }.count
        return ["total": list.count, "correct": correct, "unsure": unsure, "wrong": wrong,
                "untouched": untouched, "remaining": untouched + unsure + wrong,
                "flagged": list.filter(\.flagged).count]
    }

    private static func mark(_ result: String) -> String {
        AttemptResult(rawValue: result)?.mark ?? "?"
    }

    // MARK: - 書き込み

    private static func record(workbookId: String, body: [String: Any]) -> [String: Any] {
        let start = (body["startNo"] as? Int) ?? 0
        let results = (body["results"] as? [String]) ?? []
        let on = (body["attemptedOn"] as? String) ?? JSTDate.todayString()
        let batchId = "batch-\(next())"
        let now = ISO8601DateFormatter().string(from: Date())
        for (i, r) in results.enumerated() {
            attempts.append(Attempt(id: "a-\(next())", workbookId: workbookId, no: start + i, result: r,
                                    on: on, batchId: batchId, createdAt: now))
        }
        return ["batchId": batchId, "count": results.count, "completedTasks": 0, "workbook": detail(workbookId)]
    }

    private static func next() -> Int {
        serial += 1
        return serial
    }

    // MARK: - 見本の記録

    private static func seedAttempts() -> [Attempt] {
        var list: [Attempt] = []
        var n = 0
        func add(_ wb: String, _ start: Int, _ marks: String, daysAgo: Int, batch: String) {
            let on = JSTDate.todayString(offsetDays: -daysAgo)
            for (i, ch) in marks.enumerated() {
                let result: String
                switch ch {
                case "o": result = "correct"
                case "s": result = "unsure"
                case "x": result = "wrong"
                default: continue
                }
                n += 1
                list.append(Attempt(id: "seed-\(n)", workbookId: wb, no: start + i, result: result, on: on,
                                    batchId: batch, createdAt: "\(on)T20:\(String(format: "%02d", n % 60)):00+09:00"))
            }
        }
        // 点と直線: ほぼ終わり
        add("wb-4step", 480, "ooooosoooxoooooooooo", daysAgo: 12, batch: "seed-b1")
        add("wb-4step", 485, "o", daysAgo: 9, batch: "seed-b2")
        add("wb-4step", 489, "o", daysAgo: 9, batch: "seed-b2")
        // 円の方程式: 500〜516 を何度か。515 は 3 回続けて ×
        add("wb-4step", 500, "oooosoxooooo", daysAgo: 7, batch: "seed-b3")
        add("wb-4step", 512, "ooxxo", daysAgo: 5, batch: "seed-b4")
        add("wb-4step", 514, "ox", daysAgo: 3, batch: "seed-b5")
        add("wb-4step", 506, "o", daysAgo: 3, batch: "seed-b6")
        add("wb-4step", 515, "x", daysAgo: 1, batch: "seed-b7")
        // 時制: 1〜24
        add("wb-nextage", 1, "oooosooxoooosoooooxooooo", daysAgo: 2, batch: "seed-b8")
        add("wb-nextage", 8, "o", daysAgo: 1, batch: "seed-b9")
        return list
    }

    // MARK: - 問題集を足す

    private static var catalog: [String: Any] {
        ["workbooks": [
            ["id": "wb-4step", "title": "4STEP 数学II", "subject": "数学", "publisher": "数研出版", "unitCount": 7, "usedBy": 3, "added": true],
            ["id": "wb-nextage", "title": "Next Stage 英文法", "subject": "英語", "publisher": "桐原書店", "unitCount": 3, "usedBy": 5, "added": true],
            ["id": "wb-blue", "title": "青チャート 数学II+B", "subject": "数学", "publisher": "数研出版", "unitCount": 42, "usedBy": 2, "added": false],
            ["id": "wb-sem", "title": "セミナー化学基礎", "subject": "理科", "publisher": "第一学習社", "unitCount": 18, "usedBy": 4, "added": false],
        ]]
    }

    private static var tocDraft: [String: Any] {
        ["title": "青チャート 数学II+B", "subject": "数学",
         "units": [
            ["chapter": "第1章 式と証明", "title": "整式の除法", "pageStart": 10, "pageEnd": 15],
            ["chapter": "第1章 式と証明", "title": "分数式", "pageStart": 16, "pageEnd": 21],
            ["chapter": "第1章 式と証明", "title": "恒等式", "pageStart": 22, "pageEnd": 27],
         ],
         "notes": "問題番号は読み取れませんでした。手で入れてください。"]
    }
}
#endif
