#if canImport(SwiftData)
  import Foundation
  import SwiftData

  @Model final class Summary {
    @Attribute(.unique) var key: UUID
    var payload: Data
    init(_ trip: Trip) throws {
      key = trip.id
      payload = try JSONEncoder().encode(trip)
    }
  }
  @Model final class Detail {
    var key: UUID
    var date: Date
    var payload: Data
    init(_ sample: Sample, key: UUID) throws {
      self.key = key
      date = sample.time
      payload = try JSONEncoder().encode(sample)
    }
  }
  @MainActor final class Store {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    private var current: Summary?
    init(demo: Bool, inMemory: Bool = false) throws {
      let config = ModelConfiguration(
        demo ? "Simulation" : "Vehicle", isStoredInMemoryOnly: inMemory, groupContainer: .none,
        cloudKitDatabase: .none)
      container = try ModelContainer(for: Summary.self, Detail.self, configurations: config)
    }
    func load(days: Int) throws -> [Trip] {
      let limit = Date.now.addingTimeInterval(-Double(days) * 86400)
      try context.delete(model: Detail.self, where: #Predicate { $0.date < limit })
      var trips = [Trip]()
      for row in try context.fetch(FetchDescriptor<Summary>()) {
        var t = try JSONDecoder().decode(Trip.self, from: row.payload)
        let expireReport = t.vehicleReport != nil && t.last < limit
        if expireReport { t.vehicleReport = nil }
        let scanCount = t.scans?.count
        t.scans?.removeAll { $0.updated < limit }
        if t.scans?.isEmpty == true {
          t.scans = nil
          t.freeze = [:]
          t.freezeCode = nil
        }
        let recover = !t.closed
        if recover {
          t.detect(nil, at: t.last, values: [:])
          t.events?.interrupt(.recoveredSession)
          t.gaps += 1
          t.closed = true
        }
        if recover || expireReport || t.scans?.count != scanCount {
          row.payload = try JSONEncoder().encode(t)
        }
        trips.append(t)
      }
      try context.save()
      return trips.sorted { $0.start > $1.start }
    }
    func save(_ t: Trip, sample: Sample?) throws {
      if let current, current.key == t.id {
        current.payload = try JSONEncoder().encode(t)
      } else {
        let row = try Summary(t)
        context.insert(row)
        current = row
      }
      if let sample { context.insert(try Detail(sample, key: t.id)) }
      try context.save()
    }
    func samples(_ key: UUID) throws -> [Sample] {
      try Self.samples(key, in: context)
    }

    func samples(_ key: UUID, from start: Date, through end: Date) async throws -> [Sample] {
      guard end >= start else { return [] }
      let container = self.container
      let reading = Task.detached(priority: .userInitiated) {
        let reader = ModelContext(container)
        let query = FetchDescriptor<Detail>(
          predicate: #Predicate { $0.key == key && $0.date >= start && $0.date <= end },
          sortBy: [SortDescriptor(\.date)])
        let decoder = JSONDecoder()
        return try reader.fetch(query).map { detail in
          try Task.checkCancellation()
          return try decoder.decode(Sample.self, from: detail.payload)
        }
      }
      return try await withTaskCancellationHandler(
        operation: { try await reading.value }, onCancel: { reading.cancel() })
    }

    private nonisolated static func samples(_ key: UUID, in context: ModelContext) throws
      -> [Sample]
    {
      let query = FetchDescriptor<Detail>(
        predicate: #Predicate { $0.key == key }, sortBy: [SortDescriptor(\.date)])
      return try context.fetch(query).map {
        try JSONDecoder().decode(Sample.self, from: $0.payload)
      }
    }

    func export(trips: [Trip], csv: Bool, to url: URL) async throws {
      let container = self.container
      let writing = Task.detached(priority: .utility) {
        #if os(iOS)
          try Data().write(to: url, options: [.withoutOverwriting, .completeFileProtection])
        #else
          try Data().write(to: url, options: .withoutOverwriting)
        #endif
        do {
          let file = try FileHandle(forWritingTo: url)
          defer { try? file.close() }
          let reader = ModelContext(container)
          try Archive.stream(
            trips, csv: csv,
            fetch: { trip in
              let values = try Self.samples(trip.id, in: reader).filter {
                $0.time <= trip.last || trip.closed
              }
              return Archive(trip: trip, samples: values)
            }
          ) { try file.write(contentsOf: $0) }
          try file.synchronize()
        } catch {
          try? FileManager.default.removeItem(at: url)
          throw error
        }
      }
      try await withTaskCancellationHandler(
        operation: { try await writing.value }, onCancel: { writing.cancel() })
    }
  }
#endif
