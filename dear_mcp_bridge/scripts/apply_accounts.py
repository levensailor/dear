"""Apply the small AccountBoard SwiftUI integration to a Dear checkout.

Usage: python /path/to/dear_mcp_bridge/scripts/apply_accounts.py /path/to/dear
Runs only on an exact expected base, refuses partial mismatches and double application.
"""
from pathlib import Path
import sys

if len(sys.argv) != 2:
    raise SystemExit("usage: apply_accounts.py /path/to/dear")
root = Path(sys.argv[1]).expanduser().resolve()
source = root / "Dear/Integrations/Accounts.swift"
addon = Path(__file__).resolve().parents[1] / "Dear/Integrations/AccountBillBridge.swift"
destination = root / "Dear/Integrations/AccountBillBridge.swift"
original = source.read_text()
if "AccountBillBridge.isConfigured" in original:
    raise SystemExit("AccountBillBridge already integrated; no changes made")
start = original.index("struct AccountBoard: View {")
end = original.index("private struct AccountTile: View {", start)
section = original[start:end]

changes = [
    (
        "    @State private var editing: Note?\n",
        "    @State private var editing: Note?\n"
        "    @State private var billSettings = false\n"
        "    @State private var billSyncStatus = \"\"\n"
        "    @State private var syncingBills = false\n",
    ),
    (
        "        ScrollView {\n            LazyVGrid(",
        "        ScrollView {\n"
        "            VStack(alignment: .leading, spacing: 12) {\n"
        "                HStack {\n"
        "                    Button(\"Sync bills\") { Task { await refreshBills() } }\n"
        "                        .disabled(syncingBills || !AccountBillBridge.isConfigured)\n"
        "                    Button(\"Configure bill sync\") { billSettings = true }\n"
        "                    Text(billSyncStatus).font(.caption)\n"
        "                }\n"
        "            LazyVGrid(",
    ),
    (
        "            }\n            .padding(18)\n        }\n        .background(theme.backgroundColor)",
        "            }\n            }\n            .padding(18)\n        }\n        .background(theme.backgroundColor)",
    ),
    (
        "        .sheet(item: $editing) { note in AccountSheet(folder: folder, note: note) }\n    }\n}\n",
        "        .sheet(item: $editing) { note in AccountSheet(folder: folder, note: note) }\n"
        "        .sheet(isPresented: $billSettings) { AccountBillBridgeSettings() }\n"
        "        .task {\n"
        "            guard AccountBillBridge.isConfigured else { return }\n"
        "            let key = \"DearBillSyncLast-\\(folder)\"\n"
        "            let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast\n"
        "            if Date().timeIntervalSince(last) >= 24 * 60 * 60 { await refreshBills() }\n"
        "        }\n"
        "    }\n"
        "\n"
        "    private func refreshBills() async {\n"
        "        guard !syncingBills else { return }\n"
        "        syncingBills = true\n"
        "        defer { syncingBills = false }\n"
        "        do {\n"
        "            let count = try await AccountBillBridge.sync(folder: folder, store: store)\n"
        "            billSyncStatus = \"Updated \\(count) account tile(s)\"\n"
        "            UserDefaults.standard.set(Date(), forKey: \"DearBillSyncLast-\\(folder)\")\n"
        "        } catch {\n"
        "            billSyncStatus = error.localizedDescription\n"
        "        }\n"
        "    }\n"
        "}\n",
    ),
]
for old, new in changes:
    if section.count(old) != 1:
        raise SystemExit(f"Expected one exact anchor, got {section.count(old)}: {old[:70]!r}. No changes made")
    section = section.replace(old, new, 1)
if destination.exists():
    raise SystemExit("AccountBillBridge.swift already exists; no changes made")
source.write_text(original[:start] + section + original[end:])
destination.write_text(addon.read_text())
print("Integrated Dear bill sync SwiftUI and added AccountBillBridge.swift")
