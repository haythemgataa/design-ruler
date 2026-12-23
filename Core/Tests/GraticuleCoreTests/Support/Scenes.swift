import CoreGraphics

// The test pages and the readings Measure should give on them. Sizes are in points; the comments
// give the geometry each expected reading comes from.

private let pageLight = RGB(237, 240, 245)
private let pageDark = RGB(31, 33, 41)
private let cardDark = RGB.gray(43)
private let blue = RGB(64, 122, 237)
private let edgeLight = RGB.gray(204)
private let edgeDark = RGB.gray(61)
private let edgeControl = RGB.gray(180)
private let pageGray = RGB(243, 244, 246)
private let edgeGray = RGB(229, 231, 235)

// Two rules the expected readings follow:
// - Always counts every 1px border a line reaches, a neighbor's too: from outside a bordered box the
//   reading is 1 more per border. Smart counts one only where that lands the size on the 4pt grid.
// - A drag around a box reads what hovering inside it reads, in every mode.

extension Scene {
    static let all: [Scene] = [cards, borders, gradients, shadows, raised]

    /// Flat colors only: cards and solid buttons on a light and a dark page.
    static let cards = Scene(
        name: "cards",
        size: CGSize(width: 720, height: 300),
        background: [Box(0, 0, 360, 300, .solid(pageLight)), Box(360, 0, 360, 300, .solid(pageDark))],
        boxes: [
            Box(24, 24, 208, 180, .solid(.white), border: (1, edgeLight)),     // inside: 206 × 178
            Box(44, 152, 80, 32, .solid(blue)),
            Box(272, 24, 64, 180, .solid(.white), border: (1, edgeLight)),     // 40 right of the first card
            Box(384, 24, 208, 180, .solid(cardDark), border: (1, edgeDark)),
            Box(404, 152, 80, 32, .solid(blue)),
            Box(632, 24, 64, 180, .solid(cardDark), border: (1, edgeDark)),
        ],
        probes: [
            Probe("solid button on a white card", .flat, at: 84, 168, 80, 32),
            Probe("white card with a 1px border", .border, at: 128, 80,
                  never: Reading(206, 178), always: Reading(208, 180), smart: Reading(208, 180)),
            Probe("gap between two bordered cards", .border, at: 252, 100,
                  never: Reading(40, 300), always: Reading(42, 300), smart: Reading(40, 300)),
            // left: the screen edge, 128. right: the dark page at 360. up: the card's bottom at 204
            Probe("page below a bordered card", .border, at: 128, 250,
                  never: Reading(360, 96), always: Reading(360, 97), smart: Reading(360, 96)),
            Probe("solid button on a dark card", .flat, at: 444, 168, 80, 32),
            Probe("dark card with a 1px border", .border, at: 488, 80,
                  never: Reading(206, 178), always: Reading(208, 180), smart: Reading(208, 180)),
            Probe("gap between two dark cards", .border, at: 612, 100,
                  never: Reading(40, 300), always: Reading(42, 300), smart: Reading(40, 300)),
        ],
        drags: [
            Drag("around the solid button", .flat, around: CGRect(x: 44, y: 152, width: 80, height: 32), margin: 8, 80, 32),
            Drag("around the bordered white card", .border, around: CGRect(x: 24, y: 24, width: 208, height: 180),
                 never: Reading(206, 178), always: Reading(208, 180), smart: Reading(208, 180)),
            Drag("around the solid button on dark", .flat, around: CGRect(x: 404, y: 152, width: 80, height: 32), margin: 8, 80, 32),
        ]
    )

    /// Borders of different widths, and boxes barely off the page color.
    static let borders = Scene(
        name: "borders",
        size: CGSize(width: 720, height: 200),
        background: [Box(0, 0, 720, 200, .solid(pageLight))],
        boxes: [
            Box(24, 24, 80, 32, .solid(.white), border: (1, edgeControl)),             // 80 × 32 with its border
            Box(127, 23, 82, 34, .solid(.white), border: (1, edgeControl)),            // 80 × 32 inside its border
            Box(232, 24, 80, 32, .solid(.white), border: (2, edgeControl)),            // inside: 76 × 28
            Box(336, 24, 80, 32, .solid(.white), border: (0.5, .gray(150))),           // one device pixel at 2x
            Box(440, 24, 80, 32, .solid(.white), border: (1, edgeControl), radius: 8),
            Box(544, 24, 80, 32, .solid(blue), radius: 16),
            Box(24, 96, 400, 56, .solid(.white), border: (1, edgeLight)),              // toolbar, inside: 398 × 54
            Box(36, 108, 80, 32, .solid(.white), border: (1, edgeControl)),
            Box(124, 108, 80, 32, .solid(.white), border: (1, edgeControl)),           // 8 right of the first button
            Box(448, 96, 120, 56, .solid(RGB(240, 243, 248))),                         // 3 levels off the page
            Box(592, 96, 104, 56, .solid(RGB(239, 242, 247))),                         // 2 levels off the page
        ],
        probes: [
            Probe("button, 80 × 32 with its 1px border", .border, at: 64, 40,
                  never: Reading(78, 30), always: Reading(80, 32), smart: Reading(80, 32)),
            Probe("field, 80 × 32 inside its 1px border", .border, at: 168, 40,
                  never: Reading(80, 32), always: Reading(82, 34), smart: Reading(80, 32)),
            Probe("2px border", .border, at: 272, 40, 76, 28),
            Probe("hairline border (1 device pixel)", .border, at: 376, 40,
                  never: Reading(79, 31), always: Reading(80, 32), smart: Reading(80, 32)).needing(.retina),
            Probe("rounded button with a 1px border", .border, at: 480, 40,
                  never: Reading(78, 30), always: Reading(80, 32), smart: Reading(80, 32)),
            Probe("solid pill", .flat, at: 584, 40, 80, 32),
            // across: the 8 between two bordered buttons. up and down: the toolbar's inside, 54, or 56 with its border
            Probe("gap between two buttons in a toolbar", .border, at: 120, 124,
                  never: Reading(8, 54), always: Reading(10, 56), smart: Reading(8, 56)),
            Probe("box 3 levels off the page", .flat, at: 508, 124, 120, 56).needing(.cleanPixels),
            Probe("box 2 levels off the page", .flat, at: 644, 124, 104, 56).needing(.cleanPixels),
        ],
        drags: [
            Drag("around the button with its border", .border, around: CGRect(x: 24, y: 24, width: 80, height: 32),
                 never: Reading(78, 30), always: Reading(80, 32), smart: Reading(80, 32)),
            Drag("around the field, 80 × 32 inside its border", .border, around: CGRect(x: 127, y: 23, width: 82, height: 34),
                 never: Reading(80, 32), always: Reading(82, 34), smart: Reading(80, 32)),
            Drag("around both toolbar buttons", .border, around: CGRect(x: 36, y: 108, width: 168, height: 32), margin: 6,
                 never: Reading(166, 30), always: Reading(168, 32), smart: Reading(168, 32)),
        ]
    )

    /// Gradient fills. Every box here has hard edges except the one that fades into the page.
    static let gradients = Scene(
        name: "gradients",
        size: CGSize(width: 720, height: 260),
        background: [Box(0, 0, 720, 260, .solid(pageLight))],
        boxes: [
            Box(24, 24, 120, 40, .vertical(RGB(88, 150, 255), RGB(40, 100, 220))),
            Box(168, 24, 208, 120, .vertical(.white, RGB(244, 244, 246))),             // 11 levels over its height
            Box(400, 24, 296, 60, .horizontal(RGB(255, 120, 80), RGB(255, 200, 80))),
            Box(420, 42, 60, 24, .solid(.white), radius: 12),                          // pill on the banner
            Box(400, 108, 80, 80, .diagonal(RGB(120, 80, 255), RGB(255, 80, 160))),
            Box(504, 108, 40, 80, .vertical(.white, .gray(40))),                       // 1.3 levels per pixel at 2x
            Box(568, 108, 128, 40, .vertical(.gray(250), .gray(230)), border: (1, .gray(170))),
            Box(24, 168, 352, 40, .vertical(RGB(60, 70, 90), RGB(110, 120, 140))),     // header: ends in a hard edge
            Box(24, 208, 352, 28, .solid(.white)),
            Box(568, 168, 128, 68, .vertical(blue, pageLight)),                        // fades into the page
        ],
        probes: [
            Probe("button with a vertical gradient", .gradient, at: 84, 44, 120, 40),
            Probe("card with a faint vertical gradient", .gradient, at: 272, 84, 208, 120),
            // left: the pill's end at 480. right: the banner's end at 696
            Probe("banner with a horizontal gradient, beside a pill", .gradient, at: 600, 54, 216, 60),
            Probe("white pill on the gradient banner", .gradient, at: 450, 54, 60, 24),
            Probe("square with a diagonal gradient", .gradient, at: 440, 148, 80, 80),
            Probe("steep vertical gradient", .gradient, at: 524, 148, 40, 80),
            Probe("gradient button with a 1px border", .gradient, at: 632, 128,
                  never: Reading(126, 38), always: Reading(128, 40), smart: Reading(128, 40)),
            Probe("header gradient that ends in a hard edge", .gradient, at: 200, 188, 352, 40),
            Probe("white block under the header gradient", .gradient, at: 200, 222, 352, 28),
            // up: its top at 168. down: no edge where it fades out, so on to the screen edge at 260
            Probe("gradient that fades into the page", .gradient, at: 632, 184, 128, 92),
        ],
        drags: [
            Drag("around the gradient button", .gradient, around: CGRect(x: 24, y: 24, width: 120, height: 40), 120, 40),
            Drag("around the steep gradient", .gradient, around: CGRect(x: 504, y: 108, width: 40, height: 80), 40, 80),
        ]
    )

    /// Soft shadows around cards.
    static let shadows = Scene(
        name: "shadows",
        size: CGSize(width: 720, height: 300),
        background: [Box(0, 0, 720, 300, .solid(pageLight)), Box(520, 24, 176, 252, .solid(.white))],
        boxes: [
            Box(40, 40, 200, 120, .solid(.white), shadow: Shadow(dy: 8, blur: 24, color: RGB(0, 0, 0, 0.18))),
            Box(288, 40, 200, 120, .solid(.white), shadow: Shadow(dy: 8, blur: 24, color: RGB(0, 0, 0, 0.18))),   // 48 right of the first
            Box(40, 200, 200, 72, .solid(.white), radius: 12, shadow: Shadow(dy: 4, blur: 12, color: RGB(0, 0, 0, 0.15))),
            Box(552, 80, 112, 80, .solid(.white), shadow: Shadow(dy: 2, blur: 8, color: RGB(0, 0, 0, 0.2))),     // white on the white panel
        ],
        probes: [
            Probe("card with a soft shadow", .shadow, at: 140, 100, 200, 120),
            Probe("gap between two shadowed cards", .shadow, at: 264, 100, 48, 300),
            // across: the screen edge to the white panel at 520. up: the card at 160. down: the next card at 200
            Probe("page just under a card, in its shadow", .shadow, at: 140, 172, 520, 40),
            Probe("white card on white, set off by its shadow", .shadow, at: 608, 120, 112, 80),
            // up: the panel's top at 24. down: the card's top at 80, through the shadow's faint upper end
            Probe("white panel above the shadowed card", .shadow, at: 608, 50, 176, 56),
            Probe("rounded card with a soft shadow", .shadow, at: 140, 236, 200, 72),
        ],
        drags: [
            Drag("around a shadowed card", .shadow, around: CGRect(x: 40, y: 40, width: 200, height: 120), margin: 30, 200, 120),
            Drag("around the white card on white", .shadow, around: CGRect(x: 552, y: 80, width: 112, height: 80), margin: 16, 112, 80),
        ]
    )

    /// A 1px border and a shadow on the same card: the web's usual card. The shadow starts at about
    /// the border's own color, so the border has to be told from the shadow's first pixels.
    static let raised = Scene(
        name: "raised",
        size: CGSize(width: 720, height: 300),
        background: [Box(0, 0, 720, 300, .solid(pageGray))],
        boxes: [
            Box(40, 40, 200, 100, .solid(.white), border: (1, edgeGray), shadow: Shadow(dy: 1, blur: 3, color: RGB(0, 0, 0, 0.1))),
            Box(264, 40, 200, 100, .solid(.white), border: (1, edgeGray), shadow: Shadow(dy: 1, blur: 3, color: RGB(0, 0, 0, 0.1))),     // 24 right of the first
            Box(40, 164, 200, 100, .solid(.white), border: (1, edgeGray), shadow: Shadow(dy: 1, blur: 3, color: RGB(0, 0, 0, 0.1))),     // 24 under the first
            Box(264, 164, 200, 100, .solid(.white), border: (1, edgeGray), radius: 8, shadow: Shadow(dy: 2, blur: 4, color: RGB(0, 0, 0, 0.2))),
            Box(504, 40, 176, 100, .solid(.white), border: (1, edgeGray), shadow: Shadow(dy: 0, blur: 12, color: RGB(0, 0, 0, 0.12))),
            Box(504, 164, 176, 100, .solid(.white), border: (1, edgeGray), shadow: Shadow(dy: 8, blur: 16, color: RGB(0, 0, 0, 0.15))),
        ],
        probes: [
            Probe("bordered card with a tight shadow", .shadow, at: 140, 90,
                  never: Reading(198, 98), always: Reading(200, 100), smart: Reading(200, 100)),
            Probe("gap between two bordered cards with shadows", .shadow, at: 252, 90,
                  never: Reading(24, 300), always: Reading(26, 300), smart: Reading(24, 300)),
            // across: nothing but the page and the ends of shadows, screen edge to screen edge
            Probe("page between two stacked bordered cards with shadows", .shadow, at: 140, 152,
                  never: Reading(720, 24), always: Reading(720, 26), smart: Reading(720, 24)),
            Probe("rounded bordered card with a strong shadow", .shadow, at: 364, 214,
                  never: Reading(198, 98), always: Reading(200, 100), smart: Reading(200, 100)),
            Probe("bordered card with an even shadow", .shadow, at: 592, 90,
                  never: Reading(174, 98), always: Reading(176, 100), smart: Reading(176, 100)),
            Probe("bordered card with a large shadow", .shadow, at: 592, 214,
                  never: Reading(174, 98), always: Reading(176, 100), smart: Reading(176, 100)),
        ],
        drags: [
            Drag("around a bordered card with a tight shadow", .shadow, around: CGRect(x: 40, y: 40, width: 200, height: 100),
                 never: Reading(198, 98), always: Reading(200, 100), smart: Reading(200, 100)),
            Drag("around a bordered card with an even shadow", .shadow, around: CGRect(x: 504, y: 40, width: 176, height: 100), margin: 16,
                 never: Reading(174, 98), always: Reading(176, 100), smart: Reading(176, 100)),
        ],
        // A border is told from the shadow behind it by being exactly one color for a point: that
        // takes two pixels a point, and pixels the capture hasn't dithered
        needs: [.retina, .cleanPixels]
    )
}
