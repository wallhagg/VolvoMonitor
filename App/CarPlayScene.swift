#if APPROVED_CARPLAY
  import CarPlay
  import UIKit

  // Only register after Apple approves this exact use and list template.
  @MainActor final class CarPlayScene: UIResponder, CPTemplateApplicationSceneDelegate {
    private var refresh: Task<Void, Never>?
    private let list = CPListTemplate(title: "Volvo Monitor", sections: [])
    func templateApplicationScene(
      _ templateApplicationScene: CPTemplateApplicationScene,
      didConnect interfaceController: CPInterfaceController
    ) {
      refresh?.cancel()
      update()
      interfaceController.setRootTemplate(list, animated: false, completion: nil)
      refresh = Task { [weak self] in
        while !Task.isCancelled {
          try? await Task.sleep(for: .seconds(10))
          guard !Task.isCancelled, let self else { return }
          self.update()
        }
      }
    }
    func templateApplicationScene(
      _ templateApplicationScene: CPTemplateApplicationScene,
      didDisconnectInterfaceController interfaceController: CPInterfaceController
    ) {
      refresh?.cancel()
      refresh = nil
    }
    private func update() {
      guard let data = Snapshot.shared?.data(forKey: "snapshot"),
        let s = try? JSONDecoder().decode(Snapshot.self, from: data)
      else {
        list.updateSections([])
        return
      }
      let p = s.preferences
      let valid = Date() < s.expiry && !s.values.isEmpty
      let title = (s.demo ? "DEMO · " : "") + "DPF"
      var items = [
        CPListItem(text: title, detailText: p.label(valid ? s.status.rawValue : "stale"))
      ]
      if valid {
        for m in s.custom {
          items.append(
            CPListItem(
              text: p.label(m.rawValue), detailText: m.display(s.values[m], imperial: p.imperial)))
        }
      }
      items.forEach { $0.isEnabled = false }
      list.updateSections([CPListSection(items: items)])
    }
  }
#endif
