//
//  SharedKeys.swift
//  AppCore
//
//  Created by Vladimir Gusev on 31.03.2026.
//

public import Sharing

extension SharedReaderKey where Self == AppStorageKey<Bool>.Default {
    public static var onboardingCompleted: Self {
        Self[.appStorage("onboardingCompleted"), default: false]
    }
}
