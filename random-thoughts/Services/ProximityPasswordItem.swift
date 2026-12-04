import Foundation
import Security

enum ProximityPasswordItem {
    static func save(
        _ password: String,
        matching query: [String: Any],
        update: (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate,
        add: (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
    ) -> OSStatus {
        let data = Data(password.utf8)
        let status = update(query as CFDictionary, [kSecValueData: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status }

        var item = query
        item[String(kSecValueData)] = data
        item[String(kSecAttrLabel)] = "随想蓝牙解锁密码"
        return add(item as CFDictionary)
    }
}
