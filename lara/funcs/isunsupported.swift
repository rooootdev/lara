//
//  isunsupported.swift
//  lara
//
//  Created by ruter on 30.03.26.
//

import UIKit
import Darwin

func devicemachine() -> String {
    var sysinfo = utsname()
    uname(&sysinfo)

    let mirror = Mirror(reflecting: sysinfo.machine)
    return mirror.children.reduce("") { identifier, element in
        guard let value = element.value as? Int8, value != 0 else { return identifier }
        return identifier + String(UnicodeScalar(UInt8(value)))
    }
}

func hasmie() -> Bool {
    let machine = devicemachine()
    
    if machine.contains("iPhone18,") {
        return true
    }
    
    return false
}

func isunsupported() -> Bool {
    let v = ProcessInfo.processInfo.operatingSystemVersion

#if LARA_ENABLE_TERMINUS_BACKEND
    // Exact Terminus profiles only: iPhone18,1/18,2 on iOS 27.0.1.
    // Build (24A446) is re-checked natively in terminus_is_exact_profile()
    // before ds_run routes to Terminus; never blanket-allow iOS 27/A19.
    if (devicemachine() == "iPhone18,1" || devicemachine() == "iPhone18,2")
        && v.majorVersion == 27 && v.minorVersion == 0 && v.patchVersion == 1 {
        return isdebugged()
    }
#endif
    
    if v.majorVersion < 16 {
        return true
    }
    
    if v.majorVersion > 26 {
        return true
    }
    
    if v.majorVersion == 26 {
        if v.minorVersion > 0 { return true }
        if v.minorVersion == 0 && v.patchVersion > 1 { return true }
    }
    
    if hasmie() {
        return true
    }
    
    if isdebugged() {
        return true
    }
    
    return false
}
