import PDFKit

@main
struct PrintPlanTests {
    static func main() throws {
        let all = try selectedPages(nil, pageCount: 5)
        precondition(Array(all) == [1,2,3,4,5])
        let ranges = try selectedPages("\u{ff16}\u{3001} \u{ff12} – \u{ff13}\u{ff0c}3-4, 8\u{81f3}9", pageCount: 9)
        precondition(Array(ranges) == [2,3,4,6,8,9])
        for bad in ["", " ", "0", "7", "2-7", "4-2", "1--2", "-3", "3-", "1,,2",
                    "1 2", "1.5", "3,", "page 1", String(repeating: "9", count: 60)] {
            do {
                _ = try selectedPages(bad, pageCount: 6)
                fatalError("Unexpectedly accepted \(bad)")
            } catch is PageRangeProblem {}
        }

        // Check every nonempty selection of eight pages in both feed orders and reload modes.
        var checked = 0
        for mask in 1..<256 {
            let list = (1...8).filter { mask & (1 << ($0 - 1)) != 0 }
            for reverse in [true, false] {
                for reloadAll in [true, false] {
                    let plan = PrintPlan(pages: IndexSet(list), reverse: reverse,
                                         rotate: false, reloadAll: reloadAll)
                    precondition(plan.needsBacks == !plan.backs.isEmpty)
                    let loose = list.count > 1 && list.count % 2 == 1
                    precondition(plan.unpaired == (loose ? list.last : nil))
                    precondition(plan.setAside == (loose && !reloadAll ? list.last : nil))
                    precondition(plan.sheetCount == (list.count + 1) / 2)
                    let backs = reverse ? Array(plan.backs.reversed()) : plan.backs
                    var actual: [Int] = []
                    for (i, front) in plan.fronts.enumerated() {
                        guard case let .source(n) = front else { fatalError("Missing front") }
                        actual.append(n)
                        if i < backs.count {
                            switch backs[i] {
                            case let .source(b): actual.append(b)
                            case let .placeholder(last):
                                precondition(reloadAll && loose && last == n && n == list.last)
                            }
                        }
                    }
                    precondition(backs.count == list.count / 2 + (loose && reloadAll ? 1 : 0))
                    precondition(actual == list)
                    checked += 1
                }
            }
        }

        // Check all triples of one to six pages, including all-single stacks.
        var stacked = 0
        for a in 1...6 {
            for b in 1...6 {
                for c in 1...6 {
                    let ends = IndexSet([a,a+b,a+b+c])
                    for reverse in [true, false] {
                        let plan = PrintPlan(pages: IndexSet(integersIn: 1...(a+b+c)), reverse: reverse,
                                             rotate: false, reloadAll: false, fileEnds: ends)
                        precondition(plan.needsBacks == !plan.backs.isEmpty)
                        let fronts = plan.fronts
                        let backs = reverse ? Array(plan.backs.reversed()) : plan.backs
                        precondition(plan.sheetCount == (a+1)/2 + (b+1)/2 + (c+1)/2)
                        precondition(backs.count == (a+b+c == 3 ? 0 : fronts.count))
                        var next = 1
                        for (i, front) in fronts.enumerated() {
                            precondition(front == .source(next))
                            if ends.contains(next) {
                                if !backs.isEmpty { precondition(backs[i] == .placeholder(backOf: next)) }
                            } else {
                                next += 1
                                precondition(backs[i] == .source(next))
                            }
                            next += 1
                        }
                        precondition(next == a+b+c+1)
                        stacked += 1
                    }
                }
            }
        }
        print("Passed \(stacked) multi-document duplex layouts.")

        for (filter,input,want) in [(PageFilter.odd,"",[1,3,5]),(.even,"",[2,4]),(.one,"３",[3]),
                                     (.from,"4",[4,5]),(.exclude,"2–3，5",[1,4]),(.exclude,"1-5",[])] {
            let chosen = try filter.select(input,count:5)
            precondition(Array(chosen) == want)
        }
        var repeated = 0
        for mask in 1..<128 {
            let selected = (1...7).filter { mask & (1 << ($0 - 1)) != 0 }
            for reversed in [true,false] {
                for collated in [true,false] {
                    for count in [2,3,99] {
                        let plan = PrintPlan(pages: IndexSet(selected), reverse: reversed, rotate: false,
                                             reloadAll:false, copies:count, collate:collated)
                        let length = (selected.count+1)/2
                        let front = plan.fronts
                        let back = reversed ? Array(plan.backs.reversed()) : plan.backs
                        precondition(plan.setAside == nil && plan.sheetCount == length * count)
                        precondition(front.count == length * count && back.count == (selected.count == 1 ? 0 : front.count))
                        for i in front.indices {
                            let source = (collated ? i % length : i / count) * 2
                            precondition(front[i] == .source(selected[source]))
                            if !back.isEmpty {
                                precondition(back[i] == (source+1 < selected.count ? .source(selected[source+1]) : .placeholder(backOf:selected[source])))
                            }
                        }
                        repeated += 1
                    }
                }
            }
        }
        var combined = PrintPlan(pages:IndexSet(integersIn:1...6),reverse:true,rotate:false,reloadAll:true,
                                 fileEnds:[3,5,6],kind:.automatic,copies:2)
        let set: [BatchPage] = [.source(1),.source(2),.source(3),.placeholder(backOf:3),.source(4),.source(5),.source(6)]
        precondition(combined.fronts == set + [.placeholder(backOf:6)] + set && combined.backs.isEmpty && combined.sheetCount == 8)
        combined.kind = .manual
        precondition(combined.fronts == [1,3,4,6,1,3,4,6].map(BatchPage.source) && combined.backs.count == 8)
        combined.kind = .single
        combined.collate = false
        precondition(combined.fronts == [1,1,2,2,3,3,4,4,5,5,6,6].map(BatchPage.source) && combined.sheetCount == 12)
        print("PASS",repeated,"multi-copy layouts, quick filters and multi-file automatic padding")

        let pdf = PDFDocument()
        for n in 1...6 {
            let page = PDFPage()
            page.setBounds(CGRect(x: 0, y: 0, width: 400 + n, height: 600), for: .mediaBox)
            pdf.insert(page, at: n - 1)
        }
        let plan = PrintPlan(pages: [2,3,6], reverse: true, rotate: true, reloadAll: true)
        let back = try makeBatch(from: pdf, pages: plan.backs, rotate: plan.rotate)
        let result = PDFDocument(data: back.dataRepresentation()!)!
        precondition(result.pageCount == 2)
        precondition(result.page(at: 0)!.bounds(for: .mediaBox).width == 406)
        precondition(result.page(at: 1)!.bounds(for: .mediaBox).width == 403)
        precondition(result.page(at: 1)!.rotation == 180 && pdf.page(at: 2)!.rotation == 0)
        print("Passed range parsing, \(checked) duplex plans and PDF round-trip.")
    }
}
