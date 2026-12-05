import Testing
@testable import AppsInDriveCore

@Suite struct TransferQueueTests {
  @Test func aTransferStartsAtOnceWhenNothingMoves() {
    #expect(!TransferQueue().mustWait(busy: false))
  }

  @Test func aTransferWaitsWhileAnotherRuns() {
    #expect(TransferQueue().mustWait(busy: true))
  }

  @Test func aTransferWaitsBehindTheOnesAlreadyWaiting() {
    var queue = TransferQueue()
    queue.add("move:xcode")
    #expect(queue.mustWait(busy: false))
  }

  @Test func theyStartInTheOrderTheyWereAsked() {
    var queue = TransferQueue()
    queue.add("move:xcode")
    queue.add("blender")
    #expect(queue.next(busy: false) == "move:xcode")
    #expect(queue.next(busy: false) == "blender")
    #expect(queue.next(busy: false) == nil)
  }

  @Test func nothingStartsWhileATransferRuns() {
    var queue = TransferQueue()
    queue.add("move:xcode")
    #expect(queue.next(busy: true) == nil)
    #expect(queue.order == ["move:xcode"])
  }

  @Test func aTaskAskedTwiceWaitsOnce() {
    var queue = TransferQueue()
    queue.add("move:xcode")
    queue.add("move:xcode")
    #expect(queue.order == ["move:xcode"])
  }

  @Test func aTaskRemovedFromTheListNeverStarts() {
    var queue = TransferQueue()
    queue.add("move:xcode")
    queue.add("blender")
    queue.remove("move:xcode")
    #expect(queue.next(busy: false) == "blender")
  }
}
