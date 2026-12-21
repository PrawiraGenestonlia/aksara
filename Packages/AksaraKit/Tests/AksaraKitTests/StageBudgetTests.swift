import Testing

@testable import AksaraKit

@Test func sceneryRespondsToPressureAndRecoversGradually() {
  var budget = StageBudget()
  budget.select(20)
  #expect(budget.height == 1080)
  func measure(_ ms: Double) {
    budget.record(milliseconds: ms, scene: 20, height: budget.height)
  }
  measure(42)
  #expect(budget.height == 1080)
  measure(42)
  #expect(budget.height == 900)
  for _ in 0..<99 { measure(14) }
  #expect(budget.height == 900)
  measure(14)
  #expect(budget.height == 1080)
  for _ in 0..<800 { measure(7) }
  #expect(budget.height == 1440)
  for _ in 0..<100 { budget.missed() }
  #expect(budget.height == 540)
}

@Test func oldGPUCompletionsCannotReduceTheNextScene() {
  var budget = StageBudget()
  budget.select(4)
  #expect(budget.height == 810)
  budget.missed()
  budget.select(20)
  for _ in 0..<20 {
    budget.record(milliseconds: 120, scene: 4, height: 1080)
    budget.record(milliseconds: 120, scene: 20, height: 810)
    budget.record(milliseconds: .infinity, scene: 20, height: 1080)
    budget.select(20)
  }
  #expect(budget.height == 1080)
}
