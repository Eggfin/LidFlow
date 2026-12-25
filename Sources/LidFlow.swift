import AppKit
import SwiftUI

@main struct LidFlow: App {
  @NSApplicationDelegateAdaptor(Model.self) var model
  var body: some Scene {
    MenuBarExtra {
      Panel(model: model)
    } label: {
      StatusIcon(model: model)
    }.menuBarExtraStyle(.window)
  }
}

struct StatusIcon: View {
  @ObservedObject var model: Model
  var body: some View {
    Image(systemName: model.active ? "moon.stars.fill" : "laptopcomputer")
      .accessibilityLabel("LidFlow，" + model.title)
  }
}

struct Panel: View {
  @ObservedObject var model: Model
  var tint: Color { model.conflict || !model.compatible ? .orange : model.active ? .teal : .indigo }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("LidFlow").font(.system(size: 15, weight: .semibold, design: .rounded))
        Spacer()
        Label(model.ac ? "已接电" : "电池供电", systemImage: model.ac ? "bolt.fill" : "battery.75percent")
        if model.percent >= 0 { Text("\(model.percent)%").monospacedDigit() }
      }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 7)
      HStack(spacing: 12) {
        Image(
          systemName: model.active
            ? "moon.stars.fill" : model.conflict ? "exclamationmark.triangle" : "laptopcomputer"
        )
        .font(.system(size: 22, weight: .medium)).foregroundStyle(tint).frame(width: 42, height: 42)
        .background(tint.opacity(0.12), in: Circle())
        VStack(alignment: .leading, spacing: 4) {
          Text(model.title).font(.headline)
          Text(model.detail).foregroundStyle(.secondary).font(.callout)
        }
        Spacer(minLength: 0)
      }.padding(.horizontal, 7).padding(.vertical, 15)
      Divider()
      VStack(spacing: 2) {
        option("正常合盖休眠", "powersleep", false)
        option("合盖熄屏并继续运行", "moon.stars", true)
      }.padding(.vertical, 8)
      Divider()
      VStack(spacing: 11) {
        setting("仅接入电源时生效", "powerplug", $model.acOnly)
        setting(
          "低电量保护", "battery.25percent", $model.protect,
          model.protect ? "\(model.threshold)%" : "5% 兜底")
        setting(
          "登录时自动启动", "arrow.clockwise.circle", Binding(get: { model.login }, set: model.autostart))
      }.padding(.horizontal, 7).padding(.vertical, 13)
      if !model.note.isEmpty {
        Text(model.note).font(.caption).foregroundStyle(.secondary).fixedSize(
          horizontal: false, vertical: true
        ).padding([.horizontal, .bottom], 8)
      }
      Divider()
      HStack {
        Button {
          NSApp.keyWindow?.orderOut(nil)
          model.settings()
        } label: {
          Label("设置…", systemImage: "gearshape")
        }.keyboardShortcut(",")
        Spacer()
        Button("退出 LidFlow") { NSApp.terminate(nil) }.keyboardShortcut("q").disabled(model.busy)
      }.buttonStyle(.plain).foregroundStyle(.secondary).padding(.horizontal, 7).padding(.top, 12)
    }.frame(width: 300).padding(14).onAppear { model.refresh() }
  }
  func option(_ name: String, _ icon: String, _ on: Bool) -> some View {
    let selected = model.enabled == on
    return Button {
      if on { model.begin() } else { model.stop() }
    } label: {
      HStack(spacing: 9) {
        Image(systemName: icon).frame(width: 19)
        Text(name)
        Spacer()
        if selected { Image(systemName: "checkmark").fontWeight(.semibold) }
      }.foregroundStyle(selected ? Color.accentColor : Color.primary)
        .padding(.horizontal, 8).frame(height: 34)
        .background(
          selected ? Color.accentColor.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 9)
        )
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(model.busy || (on && (!model.compatible || model.conflict)))
  }
  func setting(_ name: String, _ icon: String, _ value: Binding<Bool>, _ hint: String = "")
    -> some View
  {
    HStack(spacing: 9) {
      Image(systemName: icon).foregroundStyle(.secondary).frame(width: 19)
      Text(name)
      if !hint.isEmpty { Text(hint).font(.caption).foregroundStyle(.secondary) }
      Spacer()
      Toggle(name, isOn: value).labelsHidden().accessibilityLabel(name).toggleStyle(.switch)
        .controlSize(.small)
    }
  }
}
struct Preferences: View {
  @ObservedObject var model: Model
  @State var confirm = false
  var body: some View {
    Form {
      Section("合盖与供电") {
        Toggle("仅接入电源时生效", isOn: $model.acOnly)
        Toggle("低电量保护", isOn: $model.protect)
        if model.protect {
          HStack {
            Text("保护电量")
            Slider(
              value: Binding(
                get: { Double(model.threshold) }, set: { model.threshold = Int($0.rounded()) }),
              in: 5...95, step: 1
            )
            .accessibilityLabel("保护电量")
            Text("\(model.threshold)%").monospacedDigit().frame(width: 42)
            Stepper("保护电量", value: $model.threshold, in: 5...95).labelsHidden()
          }
        }
        Text(model.protect ? "电量达到或低于 \(model.threshold)% 时恢复系统休眠。" : "保护已关闭。电量达到或低于 5% 时仍会恢复休眠。")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
      Section("启动") {
        Toggle("登录时自动启动", isOn: Binding(get: { model.login }, set: model.autostart))
        Text("每次启动均使用正常模式。首次安装保护服务需授权，同一版本可重复使用。").foregroundStyle(.secondary)
      }
      Section("安全恢复") {
        LabeledContent("当前状态", value: model.title)
        Text("后台模式也会阻止开盖时的系统自动睡眠。请保持通风，收进包前切回正常模式。").foregroundStyle(.secondary)
        Button("恢复睡眠并卸载保护服务…") { confirm = true }.disabled(model.busy)
        if !model.note.isEmpty { Text(model.note).foregroundStyle(.secondary) }
      }
    }.formStyle(.grouped).frame(width: 450, height: 535)
      .alert("结束后台运行并卸载保护服务？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("恢复正常睡眠", role: .destructive) { model.emergency() }
      } message: {
        Text("仅恢复 LidFlow 记录的修改。卸载和下次安装均需管理员授权。")
      }
  }
}
