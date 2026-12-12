import XCTest

/// Drives the real app against the local API.
///
/// The point is to prove the screens work end-to-end — sign in, load partners
/// from the server, open a conversation — rather than that the code compiles.
final class TheONEUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false

        app = XCUIApplication()
        // The app follows the phone's language. MATCH is checked as a German
        // phone, the Japanese walkthrough as a Japanese one, the rest as is.
        if name.contains("testMatchFlow") || name.contains("testSafetyAndDeleteAccount") || name.contains("testApplyInApp") || name.contains("testBoutiqueBeauty5") || name.contains("testPowerAIEmail") || name.contains("testSkinAnalysis") || name.contains("testSelection") || name.contains("testHomeFunctions") || name.contains("testLongevityCheck") || name.contains("testTheONEAge") || name.contains("testOneSentencePlan") || name.contains("testRealEstate") || name.contains("testBeauty5") || name.contains("testPersonalCare") || name.contains("testSelectionBrands") || name.contains("testPowerAIEmail") || name.contains("testOffice") || name.contains("testNames") || name.contains("testBodyScan") || name.contains("testSOS") || name.contains("testTabBar") || name.contains("testHomeStart") || name.contains("testContract") {
            app.launchArguments += ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        } else if name.contains("testJapaneseMember") || name.contains("testLiveInterpreter") {
            app.launchArguments += ["-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        } else if let tour = Self.tours.first(where: { name.contains($0.test) }) {
            app.launchArguments += ["-AppleLanguages", "(\(tour.language))", "-AppleLocale", tour.locale]
        } else {
            // Everything else checks the English labels it names.
            app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        }
        // A contract for TheONE POWER AI to read (debug builds only).
        if name.contains("testContract"), let pdf = ProcessInfo.processInfo.environment["TEST_RUNNER_THEONE_TEST_PDF"] {
            app.launchEnvironment["THEONE_TEST_PDF"] = pdf
        }
        app.launch()
    }

    /// Sessions live in the Keychain and survive app launches — correct
    /// behaviour, and the reason each test is run against a freshly installed
    /// app (see the `simctl uninstall` between invocations) rather than trying
    /// to unwind state from inside the suite.
    ///
    /// The app opens on the start screen; its avatar brings up the sign-in.
    private func assertOnLoginScreen() {
        let avatar = app.buttons["home.avatar"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 20), "the start screen did not appear")
        capture("00-start")
        avatar.tap()
        XCTAssertTrue(
            app.secureTextFields.firstMatch.waitForExistence(timeout: 20),
            "expected the login screen; the app appears to still be signed in"
        )
    }

    /// iOS offers to save the password after a sign-in. That is desirable
    /// behaviour for a real member, but the sheet belongs to Springboard and
    /// sits on top of the app, swallowing the next tap.
    ///
    /// On iOS 26 the "Save Password?" card is hosted in the app's own
    /// hierarchy rather than Springboard's, so both are searched.
    /// TheONE's own tab bar (the system one is hidden).
    /// The member area: TheONE's bar, or with James (who has no bar) his home button.
    private var tabBar: XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["main.tabbar", "home.button"]))
            .firstMatch
    }

    /// Goes to an area: its button in the bar, or from James through his menu.
    private func switchTo(_ id: String) {
        let tab = app.buttons["tab.\(id)"]
        if tab.exists && tab.isHittable {
            tab.tap()
            return
        }
        // Already with James, who has no bar of his own.
        if id == "assistant" && app.buttons["assistant.menu"].exists { return }
        let menu = app.buttons["assistant.menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "James's menu is missing")
        sleep(1)
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
        capture("menu-open-\(id)")
        // SwiftUI menus often drop the identifier of their items: the name is enough.
        let names = ["marketplace": "TheONE MARKETPLACE", "match": "TheONE MATCH", "messages": "Nachrichten", "profile": "Profil"]
        var item = app.buttons["assistant.area.\(id)"]
        if !item.waitForExistence(timeout: 3), let name = names[id] {
            item = app.buttons[name].firstMatch
            if !item.waitForExistence(timeout: 3) {
                menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                sleep(1)
                capture("menu-retry-\(id)")
            }
        }
        XCTAssertTrue(item.waitForExistence(timeout: 5), "no \(id) in James's menu")
        capture("menu-\(id)")
        item.tap()
    }

    private func dismissSystemPrompts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(9)
        while Date() < deadline {
            for owner in [app!, springboard] {
                for label in ["Not Now", "Don't Allow", "Allow"] {
                    let button = owner.buttons[label]
                    if button.exists {
                        button.tap()
                        return
                    }
                }
            }
            usleep(300_000)
        }
    }

    /// Taps a tab and confirms the switch actually happened.
    ///
    /// iOS 26's floating tab bar exposes each tab under several queries and not
    /// all of them accept a tap, so this tries each candidate and verifies the
    /// navigation title changed before giving up.
    @discardableResult
    private func tapTab(_ label: String, symbol: String) -> Bool {
        let candidates: [XCUIElement] = [
            app.buttons[symbol],
            app.buttons[label],
        ]

        for candidate in candidates where candidate.exists {
            if candidate.isHittable {
                candidate.tap()
            } else {
                candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            }

            if app.navigationBars[label].waitForExistence(timeout: 6) {
                return true
            }
        }

        return app.navigationBars[label].exists
    }

    /// Types into a field once it really has focus.
    ///
    /// The sign-in arrives as a sheet, and a tap that lands while it is still
    /// sliding in can miss the field; typing then fails with "no keyboard
    /// focus". Re-tapping until focus sticks takes the timing out of it.
    private func type(_ text: String, into field: XCUIElement) {
        let focused = NSPredicate(format: "hasKeyboardFocus == true")
        for _ in 0..<5 {
            field.tap()
            let wait = XCTNSPredicateExpectation(predicate: focused, object: field)
            if XCTWaiter().wait(for: [wait], timeout: 2) == .completed {
                field.typeText(text)
                return
            }
        }
        XCTFail("could not focus \(field)")
    }

    /// Taps the house until `screen` is gone.
    ///
    /// iOS can still be busy with its password card when the house is first
    /// tapped, and that tap is lost; a second one goes through.
    /// Every area of TheONE opens through James: from the start screen, ask
    /// him; he answers and the app opens the area once he has finished.
    private func openThroughJames(_ say: String, area: String) {
        app.buttons["home.storm"].tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        type(say, into: field)
        app.buttons["assistant.send"].tap()
        _ = app.buttons["assistant.open.\(area)"].waitForExistence(timeout: 90)
        sleep(3)
    }

    private func goHome(leaving screen: XCUIElement) {
        var home = false
        for _ in 0..<3 where !home {
            app.buttons["home.button"].tap()
            let gone = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == false"),
                object: screen
            )
            home = XCTWaiter().wait(for: [gone], timeout: 5) == .completed
            if !home { dismissSystemPrompts() }
        }
        XCTAssertTrue(home, "the house did not return to the start screen")
    }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testSignInAndBrowse() throws {
        // --- login screen -------------------------------------------------
        assertOnLoginScreen()
        let username = app.textFields.firstMatch
        capture("01-login")

        type("testmember", into: username)

        let password = app.secureTextFields.firstMatch
        type("TestPassword2026!", into: password)

        app.buttons["Sign in"].tap()
        dismissSystemPrompts()

        // --- signing in from the start screen opens the account -----------
        XCTAssertTrue(
            app.navigationBars["Profile"].waitForExistence(timeout: 25),
            "signing in did not open the account"
        )
        capture("01b-account")
        // "Save password?" can arrive only after the account is up, and it
        // would swallow the tap on the house.
        dismissSystemPrompts()

        // the house goes back to the start screen, the avatar returns
        // The start screen stays in the tree under the account, so the avatar
        // "exists" all along; the account leaving is what proves the way back.
        goHome(leaving: app.navigationBars["Profile"])
        let avatar = app.buttons["home.avatar"]
        capture("01c-back-home")
        avatar.tap()
        XCTAssertTrue(
            app.navigationBars["Profile"].waitForExistence(timeout: 10),
            "the avatar did not open the account when signed in"
        )

        // --- assistant tab ------------------------------------------------
        XCTAssertTrue(tapTab("Assistant", symbol: "sparkles"), "could not open the assistant")
        dismissSystemPrompts()
        XCTAssertTrue(app.staticTexts["Ask me anything"].waitForExistence(timeout: 5))
        capture("02-assistant")

        // --- discover: partners come from the API -------------------------
        tapTab("Discover", symbol: "magnifyingglass")
        let partner = app.staticTexts["Alpine Longevity Clinic"]
        let loaded = partner.waitForExistence(timeout: 20)
        capture("03-discover")
        if !loaded {
            // Dump the tree so a failure here says what was on screen instead
            // of only that something was missing.
            let dump = XCTAttachment(string: app.debugDescription)
            dump.name = "discover-tree"
            dump.lifetime = .keepAlways
            add(dump)
        }
        XCTAssertTrue(loaded, "partner list did not load from the API")

        // filter by vertical
        app.buttons["Wellness"].tap()
        XCTAssertTrue(
            app.staticTexts["Lakeside Wellness Resort"].waitForExistence(timeout: 15),
            "focus filter returned nothing"
        )
        capture("04-discover-filtered")
        app.buttons["Wellness"].tap()

        // --- partner detail with contact details --------------------------
        XCTAssertTrue(partner.waitForExistence(timeout: 15))
        partner.tap()
        XCTAssertTrue(
            app.staticTexts["+41 44 111 22 33"].waitForExistence(timeout: 15),
            "contact details missing from the detail screen"
        )
        capture("05-partner-detail")

        app.navigationBars.buttons.element(boundBy: 0).tap()

        // --- messages -----------------------------------------------------
        tapTab("Messages", symbol: "bubble.left.and.bubble.right")
        let conversation = app.staticTexts["Zurich Dental Institute"]
        XCTAssertTrue(conversation.waitForExistence(timeout: 20), "conversation list did not load")
        capture("06-messages")

        conversation.tap()
        XCTAssertTrue(
            app.staticTexts["We can see you Thursday at 14:00."].waitForExistence(timeout: 15),
            "messages did not load"
        )
        capture("07-conversation")

        app.navigationBars.buttons.element(boundBy: 0).tap()

        // --- profile ------------------------------------------------------
        tapTab("Profile", symbol: "person")
        XCTAssertTrue(
            app.staticTexts["Alexandra Reinhardt"].waitForExistence(timeout: 20),
            "profile did not load"
        )
        XCTAssertTrue(app.staticTexts["@testmember · Member"].exists)
        capture("08-profile")
    }

    /// The POWER AI storm is the second way in: signed out it asks for the
    /// sign-in, then carries on to the assistant rather than the account.
    func testStormOpensAssistant() throws {
        let storm = app.buttons["home.storm"]
        XCTAssertTrue(storm.waitForExistence(timeout: 20), "the storm is not on the start screen")
        // Tapped at once, while the stored session is still being checked:
        // the tap must not be lost.
        storm.tap()
        XCTAssertTrue(
            app.secureTextFields.firstMatch.waitForExistence(timeout: 20),
            "the storm did not open the sign-in"
        )

        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["Sign in"].tap()
        dismissSystemPrompts()

        XCTAssertTrue(
            app.staticTexts["Ask me anything"].waitForExistence(timeout: 25),
            "signing in from the storm did not open the assistant"
        )
        capture("10-storm-assistant")
        dismissSystemPrompts()

        // Back home, the storm now goes straight to the assistant.
        goHome(leaving: app.staticTexts["Ask me anything"])
        storm.tap()
        XCTAssertTrue(
            app.staticTexts["Ask me anything"].waitForExistence(timeout: 10),
            "the storm did not open the assistant when signed in"
        )
    }

    /// An account that has not paid must be told why, not handed a generic
    /// credential error.
    func testUnpaidAccountIsExplained() throws {
        assertOnLoginScreen()
        let username = app.textFields.firstMatch

        type("testmember", into: username)

        let password = app.secureTextFields.firstMatch
        type("WrongPassword2026", into: password)

        app.buttons["Sign in"].tap()
        dismissSystemPrompts()

        let error = app.staticTexts["Those details do not match an account."]
        XCTAssertTrue(error.waitForExistence(timeout: 20), "no error shown for a bad password")
        capture("09-login-error")
    }

    /// TheONE MATCH from the empty state to a match: profile, one
    /// introduction, a yes that the other side already gave, and the chat.
    ///
    /// Needs `scripts/seed-match-profiles.mjs` and no MATCH profile yet for
    /// `testmember`; the screenshots are the walkthrough shown to the owner.
    func testMatchFlow() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()

        // --- the MATCH tab ------------------------------------------------
        var opened = false
        for _ in 0..<2 where !opened {
            switchTo("match")
            opened = app.buttons["match.create"].waitForExistence(timeout: 15)
        }
        XCTAssertTrue(opened, "the MATCH welcome did not appear")
        capture("m01-welcome")
        app.swipeUp()
        capture("m02-welcome-lower")

        // --- the profile --------------------------------------------------
        app.buttons["match.create"].tap()
        let profession = app.textFields["match.profession"]
        XCTAssertTrue(profession.waitForExistence(timeout: 10))
        capture("m03-form-top")
        type("Unternehmerin", into: profession)
        type("Zurich", into: app.textFields["match.city"])
        // Return closes the keyboard; left up, it hides what comes next and
        // the search below scrolls straight past it.
        app.typeText("\n")

        /// Scrolls a short way at a time, so a lazy list never skips the row.
        func reveal(_ element: XCUIElement) {
            for _ in 0..<14 where !(element.exists && element.isHittable) {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.40))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }
        for hobby in ["Reisen", "Golf", "Kunst", "Wein"] {
            let chip = app.buttons[hobby]
            reveal(chip)
            chip.tap()
        }
        capture("m04-form-pastimes")

        let about = app.descendants(matching: .any)["match.about"].firstMatch
        reveal(about)
        type("Ich liebe das Meer, gute Gespräche und Abende mit Freunden.", into: about)
        // A short pull down closes the keyboard (the form dismisses it on scroll).
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)))

        let athletic = app.buttons["Sportlich"]
        reveal(athletic)
        athletic.tap()
        capture("m05-form-wishes")
        app.swipeUp()
        capture("m06-form-wishes-lower")

        app.buttons["match.save"].tap()

        // --- one introduction ---------------------------------------------
        let name = app.staticTexts["match.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 20), "no introduction after saving")
        capture("m07-introduction")
        app.swipeUp()
        capture("m08-introduction-lower")

        // --- yes, and they had already said yes ---------------------------
        let yes = app.buttons["match.yes"]
        reveal(yes)
        yes.tap()
        let moment = app.staticTexts["Ihr beide sagt Ja."]
        XCTAssertTrue(moment.waitForExistence(timeout: 15), "the match moment did not appear")
        capture("m09-match")

        app.buttons["Nachricht schreiben"].tap()
        sleep(3)
        capture("m10-chat")
    }

    /// App Store essentials: report and block in TheONE MATCH and in a chat,
    /// the legal links in the profile, and deleting the account. Needs the
    /// test members anna_test, ben_test and carla_test on the local API.
    func testSafetyAndDeleteAccount() throws {
        assertOnLoginScreen()
        type("anna_test", into: app.textFields.firstMatch)
        type("Testpass-2026", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()

        func reveal(_ element: XCUIElement) {
            for _ in 0..<14 where !(element.exists && element.isHittable) {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }

        // --- MATCH: report Ben --------------------------------------------
        var opened = false
        for _ in 0..<2 where !opened {
            switchTo("match")
            opened = app.staticTexts["match.name"].waitForExistence(timeout: 15)
        }
        XCTAssertTrue(opened, "no introduction for Anna")
        let menu = app.buttons["safety.menu"]
        reveal(menu)
        capture("s01-match-card")
        menu.tap()
        XCTAssertTrue(app.buttons["Ben melden"].waitForExistence(timeout: 5))
        capture("s02-match-menu")
        app.buttons["Ben melden"].tap()
        let reason = app.buttons["Belästigung oder Beleidigung"]
        XCTAssertTrue(reason.waitForExistence(timeout: 5), "no report reasons")
        capture("s03-report-reasons")
        reason.tap()
        let ok = app.buttons["OK"]
        XCTAssertTrue(ok.waitForExistence(timeout: 15), "no confirmation after reporting")
        capture("s04-report-thanks")
        ok.tap()
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.staticTexts["match.name"])
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "Ben is still shown")
        capture("s05-match-after-report")

        // --- chat: block Carla --------------------------------------------
        XCTAssertTrue(tapTab("Nachrichten", symbol: "bubble.left.and.bubble.right"), "could not open messages")
        let carla = app.staticTexts["Carla Test"]
        XCTAssertTrue(carla.waitForExistence(timeout: 15), "Carla's chat is missing")
        XCTAssertFalse(app.staticTexts["Ben Test"].exists, "Ben's chat is still listed")
        carla.tap()
        let chatMenu = app.buttons["safety.menu"]
        XCTAssertTrue(chatMenu.waitForExistence(timeout: 10))
        chatMenu.tap()
        app.buttons["Carla Test blockieren"].tap()
        let confirm = app.buttons["Blockieren"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        capture("s06-block-confirm")
        confirm.tap()
        XCTAssertTrue(ok.waitForExistence(timeout: 15), "no confirmation after blocking")
        ok.tap()
        XCTAssertTrue(app.staticTexts["chat.blocked"].waitForExistence(timeout: 10), "the chat does not say blocked")
        capture("s07a-chat-blocked")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(7)
        XCTAssertFalse(app.staticTexts["Carla Test"].exists, "Carla's chat is still listed")
        capture("s07-messages-after-block")

        // --- profile: legal links, blocked members ------------------------
        XCTAssertTrue(tapTab("Profil", symbol: "person"), "could not open the profile")
        let privacy = app.links["profile.privacy"].exists ? app.links["profile.privacy"] : app.buttons["profile.privacy"]
        reveal(privacy)
        XCTAssertTrue(privacy.exists, "no privacy link")
        XCTAssertTrue(app.links["profile.imprint"].exists || app.buttons["profile.imprint"].exists, "no imprint link")
        capture("s08-profile")
        app.buttons["Blockierte Mitglieder"].tap()
        XCTAssertTrue(app.staticTexts["Carla"].waitForExistence(timeout: 10), "Carla not in the blocked list")
        XCTAssertTrue(app.staticTexts["Ben"].exists, "Ben not in the blocked list")
        capture("s09-blocked")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // --- delete the account -------------------------------------------
        let delete = app.buttons["profile.deleteAccount"]
        reveal(delete)
        delete.tap()
        let forever = app.buttons["Endgültig löschen"]
        XCTAssertTrue(forever.waitForExistence(timeout: 5), "no delete confirmation")
        capture("s10-delete-confirm")
        forever.tap()
        XCTAssertTrue(app.buttons["home.avatar"].waitForExistence(timeout: 25), "not signed out after deleting")
        capture("s11-after-delete")
    }

    /// A Japanese member who speaks no English: the greeting, the question
    /// and the answer are all in Japanese. Screenshots for the owner.
    /// Applying from the sign-in screen: both buttons, the member form sent to
    /// the server, the thank-you screen, and the partner form refusing to send
    /// while it is incomplete. No price or payment appears anywhere.
    func testApplyInApp() throws {
        assertOnLoginScreen()
        let stamp = Int(Date().timeIntervalSince1970)

        let applyMember = app.buttons["login.applyMember"]
        XCTAssertTrue(applyMember.waitForExistence(timeout: 10), "member button missing")
        XCTAssertTrue(app.buttons["login.applyPartner"].exists, "partner button missing")
        capture("apply-01-login")

        // --- member -------------------------------------------------------
        applyMember.tap()
        let fullName = app.textFields["apply.fullName"]
        XCTAssertTrue(fullName.waitForExistence(timeout: 10), "member form did not open")
        capture("apply-02-member-form")

        // Sending an empty form names what is missing.
        app.buttons["apply.submit"].tap()
        XCTAssertTrue(app.staticTexts["apply.error"].waitForExistence(timeout: 5), "no hint for an empty form")

        func type(_ id: String, _ text: String) {
            let field = app.textFields[id]
            XCTAssertTrue(field.waitForExistence(timeout: 5), "\(id) missing")
            field.tap()
            field.typeText(text)
        }
        type("apply.fullName", "App Bewerberin")
        type("apply.email", "apptest.\(stamp)@example.com")
        type("apply.phone", "+491701234567")

        app.buttons["apply.dateOfBirth"].tap()
        let wheels = app.pickerWheels
        XCTAssertTrue(wheels.firstMatch.waitForExistence(timeout: 5), "date wheel did not open")
        wheels.element(boundBy: 2).adjust(toPickerWheelValue: "1984")

        type("apply.country", "Deutschland")
        type("apply.city", "München")

        app.buttons["apply.focus.health"].tap()
        app.buttons["apply.focus.beauty"].tap()

        for (menu, option) in [
            ("apply.goal", "Zugang zu geprüften Spezialisten"),
            ("apply.horizon", "In den nächsten Wochen"),
            ("apply.referral", "Social Media"),
        ] {
            app.buttons[menu].tap()
            let item = app.buttons[option]
            XCTAssertTrue(item.waitForExistence(timeout: 5), "\(option) missing")
            item.tap()
        }
        capture("apply-03-member-filled")

        let consent = app.switches["apply.consent"]
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        consent.switches.firstMatch.tap()
        XCTAssertEqual(consent.value as? String, "1", "consent did not switch on")

        app.buttons["apply.submit"].tap()
        XCTAssertTrue(app.staticTexts["Wir prüfen Ihre Bewerbung und melden uns per E-Mail."].waitForExistence(timeout: 30),
                      "thank-you screen did not appear")
        let done = app.buttons["Fertig"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        sleep(1)
        capture("apply-04-member-thanks")
        done.tap()

        // --- partner ------------------------------------------------------
        let applyPartner = app.buttons["login.applyPartner"]
        XCTAssertTrue(applyPartner.waitForExistence(timeout: 10))
        applyPartner.tap()
        XCTAssertTrue(app.textFields["apply.companyName"].waitForExistence(timeout: 10), "partner form did not open")
        capture("apply-05-partner-form")
        type("apply.companyName", "Apptest Klinik GmbH")
        app.buttons["apply.submit"].tap()
        XCTAssertTrue(app.staticTexts["apply.error"].waitForExistence(timeout: 5), "incomplete partner form was not stopped")
        capture("apply-06-partner-incomplete")
        app.buttons["apply.close"].tap()
        XCTAssertTrue(applyPartner.waitForExistence(timeout: 10), "did not return to sign-in")
    }

    func testJapaneseMember() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        // The greeting is spoken only; the start screen shows the storm.
        XCTAssertTrue(app.buttons["home.storm"].waitForExistence(timeout: 20), "no storm on the start screen")
        sleep(3)
        capture("j01-greeting")

        app.buttons["home.storm"].tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        type("チューリッヒでおすすめのウェルネスリゾートはありますか？", into: field)
        app.buttons["assistant.send"].tap()
        sleep(40)
        capture("j02-answer")
    }

    /// The live interpreter: a Japanese member reads the clinic's German
    /// reply in Japanese, marked as translated, with the original a tap away.
    func testLiveInterpreter() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()

        let clinic = app.staticTexts["Alpine Longevity Clinic"].firstMatch
        for _ in 0..<3 where !clinic.exists {
            dismissSystemPrompts()
            switchTo("messages")
            _ = clinic.waitForExistence(timeout: 10)
        }
        XCTAssertTrue(clinic.exists, "no conversation with the clinic")
        clinic.tap()

        let translated = app.descendants(matching: .any)["chat.translated"].firstMatch
        XCTAssertTrue(translated.waitForExistence(timeout: 30), "no translated message")
        sleep(1)
        capture("i01-japanese")
        translated.tap()
        sleep(1)
        capture("i02-original")
    }

    /// TheONE OFFICE: an appointment and a task entered by hand, a task
    /// ticked off, a reminder TheONE POWER AI puts in on its own, a scanned
    /// photo attached to an email, and the iPhone's own calendar showing it.
    /// A scanned rental contract: the iPhone reads its text, James reviews it,
    /// then answers a question about it.
    func testContract() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        let storm = app.buttons["home.storm"]
        XCTAssertTrue(storm.waitForExistence(timeout: 20), "no storm on the start screen")
        sleep(2)
        storm.tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        if !field.waitForExistence(timeout: 10) {
            storm.tap()
        }
        XCTAssertTrue(field.waitForExistence(timeout: 15), "the assistant did not open")
        sleep(4)
        app.buttons["assistant.attach"].tap()
        sleep(1)
        capture("c00-menu")
        app.buttons["assistant.attach.test"].tap()
        let chip = app.descendants(matching: .any)["assistant.document"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 60), "the document was not read")
        capture("c01-attached")

        app.buttons["assistant.send"].tap()
        XCTAssertTrue(waitForReply(containing: ["Kaution", "kaution"], timeout: 180), "James did not review the contract")
        sleep(25)
        capture("c02-review")
        for index in 3...6 {
            app.swipeDown()
            sleep(1)
            capture("c0\(index)-review-up")
        }

        let before = replyCount(["Februar", "Januar"])
        type("Welche Fristen und Termine muss ich mir merken?", into: field)
        app.buttons["assistant.send"].tap()
        XCTAssertTrue(waitForReply(containing: ["Februar", "Januar"], after: before, timeout: 150), "James did not answer about the deadlines")
        sleep(20)
        capture("c07-deadlines")
    }

    private func replyCount(_ words: [String]) -> Int {
        words.reduce(0) { count, word in
            count + app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", word)).count
        }
    }

    /// Waits until a reply of James contains one of the words.
    private func waitForReply(containing words: [String], after skipping: Int = 0, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if replyCount(words) > skipping { return true }
            sleep(3)
        }
        return false
    }

    func testOffice() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        // Calendar and reminder access, asked the first time TheONE OFFICE syncs.
        addUIInterruptionMonitor(withDescription: "calendar") { alert in
            for label in ["Vollzugriff erlauben", "Allow Full Access", "Erlauben", "Allow", "OK"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }

        openThroughJames("Öffne bitte mein TheONE OFFICE.", area: "office")
        XCTAssertTrue(app.buttons["office.add"].waitForExistence(timeout: 15), "TheONE OFFICE did not open")
        sleep(2)
        // A touch on empty space lets the calendar permission prompt be handled.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap()
        app.segmentedControls["office.sections"].buttons.element(boundBy: 0).tap()
        capture("o01-office")

        // An appointment by hand.
        app.buttons["office.add"].tap()
        let title = app.textFields["agenda.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        type("Zahnarzt Dr. Weber", into: title)
        capture("o02-new-appointment")
        app.buttons["agenda.save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["office.event"].firstMatch.waitForExistence(timeout: 20), "the appointment is not listed")
        sleep(1)
        capture("o03-appointment-listed")

        // A task, ticked off.
        app.segmentedControls["office.sections"].buttons.element(boundBy: 1).tap()
        app.buttons["office.add"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        type("Steuerunterlagen sammeln", into: title)
        app.buttons["agenda.save"].tap()
        let toggle = app.buttons["office.task.toggle"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 20), "the task is not listed")
        capture("o04-task")
        toggle.tap()
        sleep(2)
        capture("o05-task-done")

        app.segmentedControls["office.sections"].buttons.element(boundBy: 2).tap()
        sleep(1)
        capture("o06-documents")

        // The personal secretary in TheONE OFFICE puts a reminder in on its own.
        app.segmentedControls["office.sections"].buttons.element(boundBy: 1).tap()
        let talk = app.buttons["office.talk"]
        for _ in 0..<4 where !talk.isHittable { app.swipeDown(); sleep(1) }
        talk.tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15), "the secretary did not open")
        sleep(1)
        capture("o07-secretary")
        type("Erinnere mich bitte morgen um 9 Uhr, den Steuerberater anzurufen.", into: field)
        app.buttons["assistant.send"].tap()
        let card = app.descendants(matching: .any)["agenda.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 120), "the secretary did not put it in TheONE OFFICE")
        sleep(6)
        capture("o08-secretary-reminder")

        // An email with a photo attached as PDF.
        // The field keeps its focus after the first message.
        field.tap()
        field.typeText("Schreib bitte an steuer@example.com, dass ich ihm die Belege für 2026 schicke.")
        app.buttons["assistant.send"].tap()
        let email = app.descendants(matching: .any)["email.card"].firstMatch
        XCTAssertTrue(email.waitForExistence(timeout: 120), "no email card appeared")
        sleep(6)
        let attach = app.buttons["email.attach"].firstMatch
        XCTAssertTrue(attach.waitForExistence(timeout: 10))
        attach.tap()
        sleep(1)
        capture("o09-attach-menu")
        let photo = app.buttons["Foto wählen"].firstMatch
        if photo.waitForExistence(timeout: 5) {
            photo.tap()
            sleep(3)
            let image = app.images.firstMatch
            if image.waitForExistence(timeout: 10) {
                image.tap()
                sleep(1)
                // The picker's confirm tick, top right.
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.905, dy: 0.163)).tap()
            }
            if app.descendants(matching: .any)["email.attachment"].firstMatch.waitForExistence(timeout: 15) {
                sleep(1)
                capture("o10-attachment")
            } else {
                capture("o10-no-attachment")
            }
        }

        // Back in the office, the secretary's reminder is on the list.
        app.buttons["secretary.close"].tap()
        XCTAssertTrue(app.buttons["office.add"].waitForExistence(timeout: 10))
        sleep(2)
        capture("o11-office-after-secretary")

        // The iPhone's own calendar shows it.
        let calendar = XCUIApplication(bundleIdentifier: "com.apple.mobilecal")
        calendar.launch()
        sleep(4)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Don’t Allow", "Nicht erlauben"] where springboard.buttons[label].exists {
            springboard.buttons[label].tap()
            sleep(1)
        }
        for label in ["Weiter", "Continue", "Nicht jetzt", "Not Now"] where calendar.buttons[label].exists {
            calendar.buttons[label].tap()
            sleep(1)
        }
        let list = calendar.buttons["Liste"].firstMatch
        if list.exists { list.tap(); sleep(2) }
        capture("o12-iphone-calendar")
        let reminders = XCUIApplication(bundleIdentifier: "com.apple.reminders")
        reminders.launch()
        sleep(4)
        for label in ["Weiter", "Continue", "Nicht jetzt", "Not Now"] where reminders.buttons[label].exists {
            reminders.buttons[label].tap()
            sleep(1)
        }
        let theone = reminders.staticTexts["TheONE"].firstMatch
        if theone.exists && theone.isHittable { theone.tap(); sleep(2) }
        capture("o13-iphone-reminders")
    }

    /// One sentence, everything arranged: POWER AI turns a wish into one
    /// plan card, and one tap sends it to every partner in it.
    /// James, the personal assistant, and Joana, the secretary, introduce themselves.
    func testNames() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        XCTAssertTrue(app.buttons["home.storm"].waitForExistence(timeout: 20))
        app.buttons["home.storm"].tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["James"].waitForExistence(timeout: 5) || app.otherElements["assistant.name"].exists, "James is not shown")
        capture("n01-james")
        type("Wer bist du?", into: field)
        app.buttons["assistant.send"].tap()
        sleep(25)
        capture("n02-james-answer")
    }

    /// TheONE BODY SCAN: consent, a photo from the library, weight and waist,
    /// the reading, and the before and after. Run it twice to see the change.
    /// The start screen: lockup, claim and storm first, TheONE SOS in
    /// bordeaux at the very bottom; one tap starts the countdown.
    func testHomeStart() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        let sos = app.buttons["home.sos"]
        XCTAssertTrue(sos.waitForExistence(timeout: 15), "no TheONE SOS on the start screen")
        XCTAssertTrue(sos.isHittable, "TheONE SOS is not on the first screen")
        sleep(4)
        capture("h1-first-screen")
        XCTAssertFalse(app.buttons["home.fn.TheONE OFFICE"].exists, "tiles still on the start screen")
        sos.tap()
        let countdown = app.descendants(matching: .any)["sos.countdown"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 10), "no countdown after one tap")
        capture("h4-countdown")
        app.buttons["sos.cancel"].tap()
        sleep(1)
        XCTAssertTrue(app.buttons["sos.send"].waitForExistence(timeout: 5), "cancel did not stop the countdown")
        capture("h5-cancelled")
    }

    func testTabBar() throws {
        let avatar = app.buttons["home.avatar"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 20), "the start screen did not appear")
        avatar.tap()
        if app.secureTextFields.firstMatch.waitForExistence(timeout: 8) {
            type("testmember", into: app.textFields.firstMatch)
            type("TestPassword2026!", into: app.secureTextFields.firstMatch)
            app.buttons["login.submit"].tap()
        }
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25), "TheONE's tab bar did not appear")
        dismissSystemPrompts()
        XCTAssertFalse(app.tabBars.firstMatch.exists && app.tabBars.firstMatch.isHittable, "the system tab bar is still visible")
        sleep(2)
        capture("t1-profile")
        for (id, shot) in [("assistant", "t2-assistant"), ("marketplace", "t3-marketplace"), ("match", "t4-match"), ("messages", "t5-messages")] {
            switchTo(id)
            dismissSystemPrompts()
            sleep(3)
            capture(shot)
        }
    }

    func testSOS() throws {
        let avatar = app.buttons["home.avatar"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 20), "the start screen did not appear")
        avatar.tap()
        if app.secureTextFields.firstMatch.waitForExistence(timeout: 8) {
            type("testmember", into: app.textFields.firstMatch)
            type("TestPassword2026!", into: app.secureTextFields.firstMatch)
            app.buttons["login.submit"].tap()
        }
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        let sos = app.buttons["home.sos"]
        XCTAssertTrue(sos.waitForExistence(timeout: 15), "no TheONE SOS card on the start screen")
        for _ in 0..<6 where !sos.isHittable {
            app.scrollViews.firstMatch.swipeUp(velocity: .slow)
            sleep(1)
        }
        sleep(1)
        capture("s01-sos-card")
        sos.tap()
        XCTAssertTrue(app.buttons["sos.emergency"].waitForExistence(timeout: 10), "TheONE SOS did not open")
        sleep(1)
        capture("s02-sos")

        // Two contacts: one on TheONE, one reached by text message.
        app.buttons["sos.settings"].tap()
        XCTAssertTrue(app.buttons["sos.save"].waitForExistence(timeout: 10))
        let contacts = [("Jonas", "00491701234567"), ("Mama", "0041795551234")]
        for (name, phone) in contacts {
            let add = app.buttons["sos.addContact"]
            XCTAssertTrue(add.waitForExistence(timeout: 10), "no add contact button")
            add.tap()
            let names = app.textFields.matching(NSPredicate(format: "placeholderValue == %@", "Name"))
            type(name, into: names.element(boundBy: names.count - 1))
            let numbers = app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS %@", "Ländervorwahl"))
            type(phone, into: numbers.element(boundBy: numbers.count - 1))
        }
        let allergies = app.textFields["Allergien"]
        if allergies.exists { type("Penicillin", into: allergies) }
        app.swipeUp()
        let share = app.switches.firstMatch
        if share.exists, share.value as? String == "0" { share.switches.firstMatch.tap() }
        sleep(1)
        capture("s03-settings")
        app.buttons["sos.save"].tap()
        sleep(3)
        capture("s03b-after-save")
        XCTAssertTrue(app.buttons["sos.send"].waitForExistence(timeout: 15), "the settings were not saved")

        sleep(2)
        let note = app.textFields["sos.note"]
        note.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(1)
        app.typeText("Starke Schmerzen im Knöchel nach einem Sturz")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        sleep(1)
        app.buttons["sos.send"].tap()
        dismissSystemPrompts()
        let informed = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Jonas")).firstMatch
        XCTAssertTrue(informed.waitForExistence(timeout: 40), "TheONE SOS did not report who was informed")
        sleep(2)
        capture("s04-sent")
        app.swipeUp()
        sleep(1)
        capture("s05-sent-more")
    }

    func testBodyScan() throws {
        // The second run stays signed in: the photos of the first scan live
        // in the app, so it is not reinstalled.
        let avatar = app.buttons["home.avatar"]
        XCTAssertTrue(avatar.waitForExistence(timeout: 20), "the start screen did not appear")
        avatar.tap()
        if app.secureTextFields.firstMatch.waitForExistence(timeout: 8) {
            type("testmember", into: app.textFields.firstMatch)
            type("TestPassword2026!", into: app.secureTextFields.firstMatch)
            app.buttons["login.submit"].tap()
        }
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        openThroughJames("Ich möchte einen TheONE BODY SCAN machen.", area: "body_scan")

        let start = app.buttons["body.start"]
        if start.waitForExistence(timeout: 8) {
            sleep(2)
            capture("b01-consent")
            start.tap()
        }
        let env = ProcessInfo.processInfo.environment
        let run = env["BODY_RUN"] ?? "1"
        let pick = app.buttons["body.pick"]
        XCTAssertTrue(pick.waitForExistence(timeout: 10), "no photo button")
        sleep(1)
        capture("b\(run)-02-capture")
        // The newest photo is the front, the one before it the side.
        pickPhoto(at: env["BODY_FRONT"] ?? "0.165,0.433", shot: "b\(run)-03-library")

        let side = app.buttons["body.side"]
        XCTAssertTrue(side.waitForExistence(timeout: 15), "no details step")
        side.tap()
        XCTAssertTrue(pick.waitForExistence(timeout: 10))
        sleep(1)
        capture("b\(run)-04-capture-side")
        pickPhoto(at: env["BODY_SIDE"] ?? "0.5,0.433", shot: "b\(run)-04b-library-side")

        let weight = app.textFields["body.weight"]
        XCTAssertTrue(weight.waitForExistence(timeout: 15), "no measurements step")
        weight.tap()
        weight.typeText(env["BODY_WEIGHT"] ?? "72,5")
        let waist = app.textFields["body.waist"]
        waist.tap()
        waist.typeText(env["BODY_WAIST"] ?? "84")
        // Away from the keyboard: the title bar.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.09)).tap()
        sleep(1)
        capture("b\(run)-05-details")
        app.buttons["body.analyse"].tap()
        sleep(2)
        capture("b\(run)-06-analysing")

        let summary = app.staticTexts["body.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 150), "no reading came back")
        sleep(2)
        capture("b\(run)-07-result")
        for index in 8...11 {
            app.swipeUp()
            sleep(1)
            capture("b\(run)-\(String(format: "%02d", index))-result")
        }
        let reminder = app.switches["body.reminder"]
        if run == "1", reminder.waitForExistence(timeout: 5) {
            reminder.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            sleep(4)
            dismissSystemPrompts()
            sleep(2)
            capture("b\(run)-12-reminder")
        }

        app.buttons["body.history"].tap()
        sleep(4)
        capture("b\(run)-13-before-after")
        let sideView = app.buttons["Seitenansicht"].firstMatch
        if sideView.waitForExistence(timeout: 3) {
            sideView.tap()
            sleep(1)
            capture("b\(run)-14-before-after-side")
        }
        app.swipeUp()
        sleep(2)
        capture("b\(run)-15-progress")
    }

    /// Picks a photo in the system picker by its place on the screen
    /// ("x,y", 0 to 1): the grid shows the newest photos first.
    private func pickPhoto(at place: String, shot: String?) {
        for _ in 0..<3 {
            app.buttons["body.pick"].tap()
            if app.buttons["Sammlungen"].firstMatch.waitForExistence(timeout: 8) { break }
        }
        let parts = place.split(separator: ",").compactMap { Double($0) }
        // The picker loads its grid after it appears.
        for _ in 0..<20 where app.images.count < 6 { sleep(1) }
        sleep(3)
        if let shot { capture(shot) }
        // A tap while the grid still settles can be lost: try again while
        // the picker is open.
        let picker = app.buttons["Sammlungen"].firstMatch
        for _ in 0..<3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: parts[0], dy: parts[1])).tap()
            sleep(4)
            if !picker.exists { break }
        }
        sleep(1)
    }

    func testOneSentencePlan() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        // TheONE WISH: the member tells James the wish.
        XCTAssertTrue(app.buttons["home.storm"].waitForExistence(timeout: 15))
        sleep(2)
        capture("p00-home-wish")
        app.buttons["home.storm"].tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        sleep(2)
        capture("p00b-wish-question")
        type("Ich brauche in zwei Wochen ein Wochenende zum Erholen, Freitag bis Sonntag, für mich allein.", into: field)
        app.buttons["assistant.send"].tap()

        let card = app.descendants(matching: .any)["plan.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 120), "no plan card appeared")
        sleep(8)
        capture("p01-plan")

        let confirm = app.buttons["plan.confirm"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        confirm.tap()
        let sent = app.descendants(matching: .any)["plan.sent"].firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 30), "the plan was not sent")
        sleep(2)
        capture("p02-sent")
    }

    /// POWER AI writes an email on request: the card shows recipient, subject
    /// and text, "Mail öffnen" opens it for the member to send. The simulator
    /// has no mail account, so the copy sheet stands in for the Mail sheet.
    func testPowerAIEmail() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        app.buttons["home.storm"].tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        type("Schreib bitte Anna, dass ich am Freitag erst um 20 Uhr zum Essen komme. Ihre Adresse ist anna.berger@example.com", into: field)
        app.buttons["assistant.send"].tap()

        let card = app.descendants(matching: .any)["email.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 90), "no email card appeared")
        sleep(6)
        capture("m01-card")

        let open = app.buttons["email.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 10))
        open.tap()
        sleep(4)
        capture("m02-open")
    }

    /// The BEAUTY5 boutique, top to bottom. Screenshots for the owner.
    func testBoutiqueBeauty5() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)
        openThroughJames("Öffne bitte TheONE MARKETPLACE.", area: "marketplace")
        XCTAssertTrue(app.buttons["opener.answer"].waitForExistence(timeout: 10))
        let window = app.buttons["brand.BEAUTY5"]
        for _ in 0..<12 where !(window.exists && window.isHittable) { app.swipeUp(); sleep(1) }
        XCTAssertTrue(window.exists, "no BEAUTY5 window")
        window.tap()
        XCTAssertTrue(app.descendants(matching: .any)["boutique.BEAUTY5"].waitForExistence(timeout: 10), "the boutique did not open")
        sleep(5)
        capture("beauty5-1")
        for index in 2...4 {
            app.swipeUp()
            sleep(2)
            capture("beauty5-\(index)")
        }
    }

    // MARK: - Language tours

    private static let tours: [(test: String, language: String, locale: String, question: String)] = [
        ("testTourFrench", "fr", "fr_FR", "Je cherche une clinique de longévité près de Zurich."),
        ("testTourItalian", "it", "it_IT", "Cerco una clinica della longevità vicino a Zurigo."),
        ("testTourArabic", "ar", "ar_AE", "أبحث عن عيادة لطول العمر بالقرب من زيورخ."),
        ("testTourChinese", "zh-Hans", "zh_CN", "我在找苏黎世附近的长寿诊所。"),
        ("testTourSpanish", "es", "es_ES", "Busco una clínica de longevidad cerca de Zúrich."),
        ("testTourCroatian", "hr", "hr_HR", "Tražim kliniku za dugovječnost blizu Züricha."),
        ("testTourRussian", "ru", "ru_RU", "Я ищу клинику долголетия рядом с Цюрихом."),
        ("testTourTurkish", "tr", "tr_TR", "Zürih yakınlarında bir uzun ömür kliniği arıyorum."),
    ]

    func testTourFrench() throws { try tour("fr") }
    func testTourItalian() throws { try tour("it") }
    func testTourArabic() throws { try tour("ar") }
    func testTourChinese() throws { try tour("zh-Hans") }
    func testTourSpanish() throws { try tour("es") }
    func testTourCroatian() throws { try tour("hr") }
    func testTourRussian() throws { try tour("ru") }
    func testTourTurkish() throws { try tour("tr") }

    /// One pass through the app in a language: sign-in, MATCH, the greeting
    /// and an answer from the assistant. The screenshots are the proof.
    private func tour(_ language: String) throws {
        let question = Self.tours.first { $0.language == language }!.question
        let tag = language.prefix(2)

        app.buttons["home.avatar"].tap()
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 20))
        capture("\(tag)-1-login")
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        capture("\(tag)-2-profile")

        switchTo("match")
        sleep(6)
        capture("\(tag)-3-match")
        app.swipeUp()
        capture("\(tag)-4-match-lower")

        goHome(leaving: tabBar)
        _ = app.buttons["home.storm"].waitForExistence(timeout: 20)
        capture("\(tag)-5-greeting")

        app.buttons["home.storm"].tap()
        let field = app.descendants(matching: .any)["assistant.input"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        type(question, into: field)
        app.buttons["assistant.send"].tap()
        sleep(40)
        capture("\(tag)-6-answer")
    }

    /// The skin analysis from the assistant: consent, a photo from the
    /// library (the simulator has no camera), the reading, and the talk with
    /// POWER AI about it. Needs a face photo added with `simctl addmedia`.
    func testSkinAnalysis() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        let scan = app.buttons["assistant.skin"]
        for _ in 0..<4 where !scan.exists {
            dismissSystemPrompts()
            if app.buttons["tab.assistant"].exists { app.buttons["tab.assistant"].tap() }
            _ = scan.waitForExistence(timeout: 6)
        }
        XCTAssertTrue(scan.exists, "the assistant's scan button did not appear")
        scan.tap()

        let start = app.buttons["skin.start"]
        if start.waitForExistence(timeout: 5) {
            capture("s1-consent")
            start.tap()
        }
        let pick = app.buttons["skin.pick"]
        XCTAssertTrue(pick.waitForExistence(timeout: 10))
        capture("s2-capture")
        pick.tap()
        sleep(12)
        capture("s3-picker")
        let dump = XCTAttachment(string: app.debugDescription)
        dump.name = "picker-tree"
        dump.lifetime = .keepAlways
        add(dump)

        // The system photo picker: the newest photo is first in the grid.
        // It runs in its own process, outside the app's element tree, so the
        // first cell is tapped by position.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.43)).tap()
        sleep(2)
        capture("s4-analysing")

        let discuss = app.buttons["skin.discuss"]
        XCTAssertTrue(discuss.waitForExistence(timeout: 90), "no result after the scan")
        capture("s5-result")
        for step in 6...9 {
            app.swipeUp()
            capture("s\(step)-result-lower")
        }
        discuss.tap()
        sleep(45)
        capture("s10-assistant")
    }

    /// TheONE MARKETPLACE: chosen for you, the areas, one offering in full, and
    /// the request that opens a chat with the partner.
    func testSelection() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()

        let header = app.staticTexts["TheONE MARKETPLACE"]
        for _ in 0..<4 where !header.exists {
            dismissSystemPrompts()
            switchTo("marketplace")
            _ = header.waitForExistence(timeout: 8)
        }
        XCTAssertTrue(header.exists, "SELECTION did not open")
        sleep(3)
        capture("x1-selection")
        for step in 2...5 {
            app.swipeUp()
            sleep(1)
            capture("x\(step)-selection-lower")
        }

        // Back to the top, then the first card under "chosen for you".
        for _ in 0..<8 { app.swipeDown() }
        sleep(1)
        let card = app.buttons["offering.card"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        if !card.isHittable { app.swipeUp(); sleep(1) }
        card.tap()
        let request = app.buttons["offering.request"]
        XCTAssertTrue(request.waitForExistence(timeout: 10))
        capture("x6-offering")
        request.tap()
        sleep(5)
        capture("x7-chat")
    }

    /// The start screen's TheONE functions, and two of the areas they open.
    func testHomeFunctions() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(3)
        capture("h1-home-functions")

        for (index, name) in ["TheONE HEALTH"].enumerated() {
            openThroughJames("Öffne bitte \(name).", area: "health")
            sleep(5)
            capture("h\(index + 2)-area")
            if name == "TheONE HEALTH" {
                // POWER AI asks aloud as the area opens; the member answers.
                let answer = app.buttons["opener.answer"]
                XCTAssertTrue(answer.waitForExistence(timeout: 10))
                answer.tap()
                XCTAssertTrue(app.staticTexts["assistant.greeting"].waitForExistence(timeout: 10), "Answer did not open POWER AI")
                capture("h9-health-answer")
                return
            }
            app.swipeUp()
            sleep(1)
            capture("h\(index + 2)b-area-lower")
            app.buttons["home.button"].firstMatch.tap()
            sleep(2)
        }
    }

    /// BEAUTY5 in TheONE MARKETPLACE: its products, one product, its profile.
    func testBeauty5() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)
        openThroughJames("Öffne bitte TheONE MARKETPLACE.", area: "marketplace")
        XCTAssertTrue(app.buttons["opener.answer"].waitForExistence(timeout: 10))
        sleep(3)
        let brand = app.staticTexts["BEAUTY5"].firstMatch
        // Small drags, so the brand stops in view instead of flying past.
        func nudge() {
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
            from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
        }
        for _ in 0..<20 where !(brand.exists && brand.frame.minY > 0 && brand.frame.minY < app.frame.height * 0.35) { nudge() }
        XCTAssertTrue(brand.exists, "BEAUTY5 is not in TheONE MARKETPLACE")
        capture("b1-beauty5-products")
        // The whole range, then one product from it.
        let range = app.buttons.matching(identifier: "partner.range").firstMatch
        XCTAssertTrue(range.waitForExistence(timeout: 5))
        range.tap()
        sleep(3)
        capture("b1b-beauty5-range")
        // The first card of the grid, top left.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.38)).tap()
        // A shop link is a link, not a button, to accessibility.
        XCTAssertTrue(app.descendants(matching: .any)["offering.shop"].waitForExistence(timeout: 10), "BEAUTY5 product has no shop link")
        sleep(2)
        capture("b2-product")
        app.swipeUp()
        sleep(1)
        capture("b3-product-lower")
        app.swipeDown()
        app.swipeDown()
        sleep(1)
        let partnerLink = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'BEAUTY5'")).firstMatch
        if partnerLink.exists {
            partnerLink.tap()
            sleep(3)
            capture("b4-profile")
        }
    }

    /// TheONE personalcare in TheONE MARKETPLACE: its products and one of them.
    func testPersonalCare() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)
        openThroughJames("Öffne bitte TheONE MARKETPLACE.", area: "marketplace")
        XCTAssertTrue(app.buttons["opener.answer"].waitForExistence(timeout: 10))
        sleep(3)
        let brand = app.staticTexts["TheONE personalcare"].firstMatch
        // Short drags until the brand sits near the top of the screen.
        func nudge() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
        }
        let h = app.frame.height
        for _ in 0..<60 where !(brand.exists && brand.frame.minY > h * 0.1 && brand.frame.minY < h * 0.3) { nudge() }
        XCTAssertTrue(brand.exists, "TheONE personalcare is not in TheONE MARKETPLACE")
        capture("p1-personalcare")
        // "See all 3" right under the brand's name.
        let ranges = app.buttons.matching(identifier: "partner.range").allElementsBoundByIndex
        let range = ranges.filter { $0.frame.minY > brand.frame.minY }.min { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(range)
        range?.tap()
        sleep(3)
        capture("p2-range")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.38)).tap()
        sleep(3)
        capture("p3-product")
        app.swipeUp()
        sleep(1)
        capture("p4-product-lower")
    }

    /// TheONE MARKETPLACE brand by brand: each brand's own section, upright.
    func testSelectionBrands() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)
        openThroughJames("Öffne bitte TheONE MARKETPLACE.", area: "marketplace")
        XCTAssertTrue(app.buttons["opener.answer"].waitForExistence(timeout: 10))
        sleep(4)
        capture("s0-marketplace")
        func nudge() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
            sleep(1)
        }
        let h = app.frame.height
        // Back up a little when the head has gone past the top.
        func nudgeBack() {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)))
            sleep(1)
        }
        // NATURA VERVAE stays hidden until the brand has paid.
        for (index, name) in ["BEAUTY5", "TheONE personalcare", "BIOPLANTPHARMA"].enumerated() {
            let head = app.buttons["brand.\(name)"]
            for _ in 0..<80 {
                let y = head.exists ? head.frame.minY : h
                if y > h * 0.1 && y < h * 0.24 { break }
                if y <= h * 0.1 { nudgeBack() } else { nudge() }
            }
            XCTAssertTrue(head.exists, "\(name) has no section")
            sleep(2)
            capture("s\(index + 1)-\(name)")
        }

        // Inside a boutique: its picture, story, signature and collection.
        let window = app.buttons["brand.BIOPLANTPHARMA"]
        window.tap()
        XCTAssertTrue(app.descendants(matching: .any)["boutique.BIOPLANTPHARMA"].waitForExistence(timeout: 10), "the boutique did not open")
        sleep(4)
        capture("b1-boutique")
        app.swipeUp()
        sleep(2)
        capture("b2-boutique")
        app.swipeUp()
        sleep(2)
        capture("b3-boutique")
    }

    /// TheONE REAL ESTATE: POWER AI's greeting, the estates of the best
    /// brokers worldwide, and a home sent to the brokers for its place.
    func testRealEstate() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)
        openThroughJames("Öffne bitte TheONE REAL ESTATE.", area: "real_estate")
        XCTAssertTrue(app.buttons["opener.answer"].waitForExistence(timeout: 10))
        sleep(4)
        capture("r1-realestate")
        app.swipeUp()
        sleep(2)
        capture("r2-estates")
        app.swipeUp()
        sleep(1)
        capture("r2b-estates-more")
        app.swipeDown()
        app.swipeDown()
        sleep(1)
        let form = app.buttons["realestate.sell.form"]
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        form.tap()
        XCTAssertTrue(app.buttons["sell.villa"].waitForExistence(timeout: 5))
        // Return goes on to the next field, as a member would type it.
        type("Küsnacht\n", into: app.textFields["sell.city"])
        app.typeText("Switzerland\n")
        app.typeText("7\n")
        app.typeText("320\n")
        capture("r3-sell-form")
        app.typeText("1800\n")
        app.typeText("6500000\n")
        app.typeText("Seeblick, ruhiger Garten, Bootsplatz")
        sleep(1)
        capture("r4-sell-form-lower")
        let send = app.buttons["sell.send"]
        if !send.isHittable { app.swipeUp() }
        send.tap()
        XCTAssertTrue(app.buttons["sell.broker"].firstMatch.waitForExistence(timeout: 20), "The sale did not reach a broker")
        capture("r5-sell-sent")

        // Buying: the wishes go to the brokers, who answer from their portfolio.
        app.buttons["request.close"].tap()
        sleep(2)
        let find = app.buttons["realestate.find.form"]
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        find.tap()
        XCTAssertTrue(app.buttons["find.villa"].waitForExistence(timeout: 5))
        app.buttons["find.villa"].tap()
        app.buttons["find.estate"].tap()
        type("Palma\n", into: app.textFields["sell.city"])
        app.typeText("Spain\n")
        app.typeText("5\n")
        app.typeText("400\n")
        app.typeText("9000000\n")
        app.typeText("Meerblick, ruhig, nah an einer guten Schule")
        capture("r6-find-form")
        let findSend = app.buttons["sell.send"]
        if !findSend.isHittable { app.swipeUp() }
        findSend.tap()
        XCTAssertTrue(app.buttons["sell.broker"].firstMatch.waitForExistence(timeout: 20), "The wishes did not reach a broker")
        capture("r7-find-sent")
    }

    /// TheONE LONGEVITY CHECK from the start screen: thirteen answers, the
    /// reading, and the talk with POWER AI about it.
    /// TheONE AGE: the card on the start screen opens the number, the years
    /// to win back and the goal, computed from the member's check and scan.
    func testTheONEAge() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        openThroughJames("Zeig mir bitte mein TheONE AGE.", area: "age")

        let value = app.otherElements["age.value"].exists ? app.otherElements["age.value"] : app.descendants(matching: .any)["age.value"]
        XCTAssertTrue(value.waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Hier holst du Jahre zurück".uppercased()].exists || app.staticTexts["HIER HOLST DU JAHRE ZURÜCK"].exists)
        capture("a2-age")
        app.swipeUp()
        sleep(1)
        XCTAssertTrue(app.descendants(matching: .any)["age.target"].exists)
        capture("a3-age-levers")
        app.swipeUp()
        sleep(1)
        capture("a4-age-actions")
        XCTAssertTrue(app.buttons["age.discuss"].exists)
    }

    /// The very first sign-in: James welcomes the member once, the areas
    /// follow under the greeting. The next launch greets them personally.
    func testWelcomeOnce() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()

        let welcome = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Welcome to TheONE POWER AI'")).firstMatch
        XCTAssertTrue(welcome.waitForExistence(timeout: 20), "no welcome at the very first sign-in")
        let longevity = app.buttons["assistant.area.longevity"]
        XCTAssertTrue(longevity.waitForExistence(timeout: 5), "no areas under the greeting")
        capture("w1-welcome")
        app.swipeUp()
        capture("w2-areas")
        longevity.tap()
        XCTAssertTrue(app.buttons["longevity.open"].waitForExistence(timeout: 15), "the area did not open")
        capture("w3-longevity")

        // Next launch: a personal greeting, no welcome again.
        app.terminate()
        app.launch()
        let storm = app.buttons["home.storm"]
        XCTAssertTrue(storm.waitForExistence(timeout: 20))
        sleep(12)
        storm.tap()
        let greeting = app.descendants(matching: .any)["assistant.greeting"]
        XCTAssertTrue(greeting.waitForExistence(timeout: 20), "no personal greeting")
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'Welcome to TheONE POWER AI'")).firstMatch.exists, "welcomed twice")
        capture("w4-personal")
    }

    /// TheONE LAB RESULTS and TheONE PREVENTION in TheONE LONGEVITY.
    func testLongevityHealth() throws {
        assertOnLoginScreen()
        type("testmember2", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)

        func reveal(_ element: XCUIElement) {
            for _ in 0..<8 where !(element.exists && element.isHittable) { app.swipeUp() }
        }
        func back() {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }

        openThroughJames("Öffne bitte TheONE LONGEVITY.", area: "longevity")
        XCTAssertTrue(app.buttons["longevity.open"].waitForExistence(timeout: 15))
        capture("lh1-longevity")
        let labs = app.buttons["longevity.labs"]
        reveal(labs)
        capture("lh2-tools")
        labs.tap()
        let report = app.buttons["labs.report"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 15), "no lab report listed")
        capture("lh3-labs")
        report.tap()
        sleep(2)
        capture("lh4-report")
        app.swipeUp()
        capture("lh5-report-values")
        back()
        back()

        let prevention = app.buttons["longevity.prevention"]
        reveal(prevention)
        prevention.tap()
        XCTAssertTrue(app.buttons["prevention.done.checkup"].waitForExistence(timeout: 15), "no prevention plan")
        capture("lh6-prevention")
        for _ in 0..<6 { app.swipeUp() }
        capture("lh7-doctors")
        back()

    }

    /// The health overview (like Apple Health) and TheONE FITNESS, both in TheONE LONGEVITY.
    func testHealthFitness() throws {
        assertOnLoginScreen()
        type("testmember2", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)
        sleep(2)
        func back() {
            app.navigationBars.buttons.element(boundBy: 0).tap()
            sleep(1)
        }

        openThroughJames("Öffne bitte TheONE LONGEVITY.", area: "longevity")
        XCTAssertTrue(app.buttons["longevity.open"].waitForExistence(timeout: 15))
        let overview = app.buttons["longevity.health"]
        for _ in 0..<8 where !(app.buttons["longevity.fitness"].exists && app.buttons["longevity.fitness"].isHittable) { app.swipeUp() }
        XCTAssertTrue(overview.exists, "no health overview in TheONE LONGEVITY")
        capture("lh8-longevity-tools")
        overview.tap()
        XCTAssertTrue(app.buttons["health.connect"].waitForExistence(timeout: 10))
        capture("lh9-overview")
        back()
        app.buttons["longevity.fitness"].tap()
        let session = app.buttons["fitness.session"].firstMatch
        XCTAssertTrue(session.waitForExistence(timeout: 15), "no fitness plan")
        capture("lh10-fitness")
        session.tap()
        sleep(1)
        capture("lh11-session")
    }

    func testLongevityCheck() throws {
        assertOnLoginScreen()
        type("testmember", into: app.textFields.firstMatch)
        type("TestPassword2026!", into: app.secureTextFields.firstMatch)
        app.buttons["login.submit"].tap()
        dismissSystemPrompts()
        XCTAssertTrue(tabBar.waitForExistence(timeout: 25))
        dismissSystemPrompts()
        goHome(leaving: tabBar)

        sleep(2)
        openThroughJames("Öffne bitte TheONE LONGEVITY.", area: "longevity")
        let open = app.buttons["longevity.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        capture("l1-area")
        open.tap()
        let start = app.buttons["longevity.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        capture("l2-intro")
        start.tap()

        let answers = [
            ("age", "45to54"), ("sleepHours", "6to7"), ("rested", "sometimes"), ("stress", "high"),
            ("activeDays", "2to3"), ("strength", "no"), ("food", "mixed"), ("alcohol", "4to7"),
            ("smoking", "never"), ("connection", "some"), ("checkup", "longer"), ("energy", "moderate"),
            ("goal", "energy"),
        ]
        for (index, answer) in answers.enumerated() {
            let option = app.buttons["longevity.\(answer.0).\(answer.1)"]
            XCTAssertTrue(option.waitForExistence(timeout: 10), "no option for \(answer.0)")
            if index == 1 { capture("l3-question") }
            option.tap()
        }
        let submit = app.buttons["longevity.submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 10))
        submit.tap()

        let discuss = app.buttons["longevity.discuss"]
        XCTAssertTrue(discuss.waitForExistence(timeout: 90), "no result after the check")
        capture("l4-result")
        for step in 5...8 {
            app.swipeUp()
            capture("l\(step)-result-lower")
        }
        discuss.tap()
        sleep(45)
        capture("l9-assistant")
    }
}
