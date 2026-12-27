import CryptoKit
import Foundation

/// Matches the existing native Chronicles replay witness hash, without
/// changing any ordinary campaign or previously recorded fixture.
public enum Lemmings3ForumState {
  public static func stateHash(_ game: Lemmings3Runtime) -> String {
    var hash = SHA256()
    func number(_ value: Int) {
      var value = Int64(value).littleEndian
      withUnsafeBytes(of: &value) { hash.update(data: Data($0)) }
    }
    func text(_ value: String) {
      let data = Data(value.utf8)
      number(data.count)
      hash.update(data: data)
    }
    let c = game.configuration
    for value in [
      c.width, c.height, c.total, c.releaseInterval, c.releaseDelay, c.timeLimit,
      c.sourceLevelReference ?? -1, game.tick, game.released, game.saved, game.lost,
      game.reserve, game.bonusSeconds, game.isComplete ? 1 : 0,
    ] { number(value) }
    for point in [c.entrance] + c.additionalEntrances + c.exits {
      number(point.x)
      number(point.y)
    }
    for grid in [game.attributes, c.backgroundAttributes] {
      number(grid.count)
      var bytes = Data(capacity: grid.count * 2)
      for value in grid {
        bytes.append(UInt8(truncatingIfNeeded: value))
        bytes.append(UInt8(value >> 8))
      }
      hash.update(data: bytes)
    }
    number(game.lemmings.count)
    for lem in game.lemmings {
      text(lem.state.rawValue)
      text(lem.workDirection.rawValue)
      for value in [
        lem.id, lem.x, lem.y, lem.direction, lem.age, lem.fall, lem.velocityY,
        lem.tool?.rawValue ?? -1, lem.quantity, lem.swimTicks, lem.trapTicks,
        lem.mobilityTool?.rawValue ?? -1, lem.mobilityTicks, lem.charmedBy ?? -1,
        lem.charmTicks, lem.charmImmunity,
      ] { number(value) }
    }
    number(game.pickups.count)
    for box in game.pickups {
      for value in [box.id, box.tool.rawValue, box.x, box.y, box.quantity, box.ignoredBy ?? -1] {
        number(value)
      }
    }
    number(game.explosives.count)
    for bomb in game.explosives {
      for value in [
        bomb.id, bomb.tool.rawValue, bomb.x, bomb.y, bomb.velocityX, bomb.velocityY, bomb.age,
      ] { number(value) }
    }
    number(game.fireballs.count)
    for ball in game.fireballs {
      for value in [ball.x, ball.y, ball.direction, ball.age] { number(value) }
    }
    number(game.creatures.count)
    for creature in game.creatures {
      text(creature.digDirection.rawValue)
      for value in [
        creature.id, creature.kind.rawValue, creature.x, creature.y, creature.direction,
        creature.alive ? 1 : 0, creature.target ?? -1, creature.cooldown, creature.age,
        creature.moleDropDelay, creature.molePatrolTick,
      ] { number(value) }
    }
    for trap in c.traps.sorted(by: { $0.id < $1.id }) {
      number(trap.id)
      number(game.trapFrame(id: trap.id))
    }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
