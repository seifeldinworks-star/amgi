//
//  IOMaskSerializationTests.swift
//  BrowseFeatureTests
//

import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import BrowseFeature

@Suite("Image-occlusion mask numbering and text")
@MainActor
struct IOMaskSerializationTests {
    private func rect(_ ordinal: Int? = nil) -> IOMask {
        IOMask.rect(left: 0.1, top: 0.2, width: 0.3, height: 0.4, extras: [:])
            .applyingSerializationOrdinal(ordinal)
    }

    private func label(_ text: String, _ ordinal: Int? = nil) -> IOMask {
        IOMask.text(left: 0.1, top: 0.2, text: text, scale: 1, fontSize: 0.05, extras: [:])
            .applyingSerializationOrdinal(ordinal)
    }

    @Test("a new mask never takes a number another mask already has")
    func newMasksFillGaps() {
        #expect(IOMask.ordinals(for: [rect(3), rect(), rect(1), rect(), rect()]) == [3, 2, 1, 4, 5])
    }

    @Test("grouped masks keep sharing one number")
    func groupsKeepTheirNumber() {
        #expect(IOMask.ordinals(for: [rect(1), rect(1), rect()]) == [1, 1, 2])
    }

    @Test("text labels are always shown and make no card")
    func labelsAreOrdinalZero() {
        #expect(IOMask.ordinals(for: [label("Aorta"), rect(), label("Vena cava", 0)]) == [0, 1, 0])
        #expect(!IOMask.makesCards([label("Aorta")]))
        #expect(IOMask.makesCards([label("Aorta"), rect()]))
    }

    @Test("masks survive a save and reload", arguments: [
        "E=mc2", "ratio 1:2", "a:b=c", "two\nlines", "{x}", "نبض",
    ])
    func roundTrip(text: String) {
        let masks = [rect(1), rect(1), label(text, 0), rect(4)]
        #expect(parseMasks(from: IOMask.occlusionText(for: masks)) == masks)
    }

    @Test("every shape survives a save and reload", arguments: [
        IOMask.rect(left: 0.1, top: 0.2, width: 0.3, height: 0.4, extras: ["angle": "45", "oi": "1"]),
        .ellipse(left: 0.1, top: 0.2, rx: 0.15, ry: 0.25, extras: ["fill": "FF8E8ECC"]),
        .polygon(points: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.5, y: 0.2), CGPoint(x: 0.3, y: 0.7)], extras: [:]),
        .text(left: 0.1, top: 0.2, text: "Aorta", scale: 1.5, fontSize: 0.05, extras: ["fill": "000000FF"]),
    ])
    func shapesRoundTrip(shape: IOMask) {
        let mask = shape.applyingSerializationOrdinal(2)
        #expect(parseMasks(from: IOMask.occlusionText(for: [mask, rect(1)])).last == rect(1))
        #expect(parseMasks(from: mask.occlusionText(ordinal: 2)) == [mask])
    }

    @Test("a moved mask stops at the edge of the image")
    func movesStayOnTheImage() {
        let image = CGRect(x: 100, y: 100, width: 200, height: 200)
        #expect(rect().moved(by: CGPoint(x: -500, y: 0), in: image)
            == .rect(left: 0, top: 0.2, width: 0.3, height: 0.4, extras: [:]))
        #expect(rect().moved(by: CGPoint(x: 1, y: 1), in: .zero) == nil)
    }

    @Test("a drag that starts outside the image covers only the part inside it")
    func dragIsClippedToTheImage() throws {
        let canvas = OcclusionCanvasUIView(image: UIImage())
        let image = CGRect(x: 100, y: 100, width: 200, height: 200)
        let mask = canvas.normalizedMask(from: CGRect(x: 0, y: 150, width: 200, height: 50), in: image)
        #expect(mask == .rect(left: 0, top: 0.25, width: 0.5, height: 0.25, extras: [:]))
        #expect(canvas.normalizedMask(from: CGRect(x: 0, y: 0, width: 50, height: 50), in: image) == nil)
    }
}
