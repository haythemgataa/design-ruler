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
private let ink = RGB(17, 24, 39)
private let inkLight = RGB(229, 231, 235)

// What the expected readings follow, with Count 1px Borders on:
// - A box measures with its own border: from inside, the border around it counts.
// - A neighbor's border doesn't: from outside a bordered box the reading stops at the box.
// - A drag around a box reads what hovering inside it reads.
// Off, no border counts.
//
// Lines pass through text and icons: a reading is what it would be with them gone, unless text
// counts (the T key), or they sit on something that isn't one ground (stripes, a photo).

extension Scene {
    static let all: [Scene] = [cards, borders, contrast, gradients, shadows, raised, text, marks]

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
                  off: Reading(206, 178), on: Reading(208, 180)),
            Probe("gap between two bordered cards", .border, at: 252, 100,
                  off: Reading(40, 300), on: Reading(40, 300)),
            // left: the screen edge, 128. right: the dark page at 360. up: the card's bottom at 204
            Probe("page below a bordered card", .border, at: 128, 250,
                  off: Reading(360, 96), on: Reading(360, 96)),
            Probe("solid button on a dark card", .flat, at: 444, 168, 80, 32),
            Probe("dark card with a 1px border", .border, at: 488, 80,
                  off: Reading(206, 178), on: Reading(208, 180)),
            Probe("gap between two dark cards", .border, at: 612, 100,
                  off: Reading(40, 300), on: Reading(40, 300)),
        ],
        drags: [
            Drag("around the solid button", .flat, around: CGRect(x: 44, y: 152, width: 80, height: 32), margin: 8, 80, 32),
            Drag("around the bordered white card", .border, around: CGRect(x: 24, y: 24, width: 208, height: 180),
                 off: Reading(206, 178), on: Reading(208, 180)),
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
                  off: Reading(78, 30), on: Reading(80, 32)),
            Probe("field, 80 × 32 inside its 1px border", .border, at: 168, 40,
                  off: Reading(80, 32), on: Reading(82, 34)),
            Probe("2px border", .border, at: 272, 40, 76, 28),
            Probe("hairline border (1 device pixel)", .border, at: 376, 40,
                  off: Reading(79, 31), on: Reading(80, 32)).needing(.retina),
            Probe("rounded button with a 1px border", .border, at: 480, 40,
                  off: Reading(78, 30), on: Reading(80, 32)),
            Probe("solid pill", .flat, at: 584, 40, 80, 32),
            // across: the 8 between two bordered buttons, whose borders aren't the gap's. up and down:
            // the toolbar's inside, 54, or 56 with its border, which is
            Probe("gap between two buttons in a toolbar", .border, at: 120, 124,
                  off: Reading(8, 54), on: Reading(8, 56)),
            Probe("box 3 levels off the page", .flat, at: 508, 124, 120, 56).needing(.cleanPixels),
            Probe("box 2 levels off the page", .flat, at: 644, 124, 104, 56).needing(.cleanPixels),
        ],
        drags: [
            Drag("around the button with its border", .border, around: CGRect(x: 24, y: 24, width: 80, height: 32),
                 off: Reading(78, 30), on: Reading(80, 32)),
            Drag("around the field, 80 × 32 inside its border", .border, around: CGRect(x: 127, y: 23, width: 82, height: 34),
                 off: Reading(80, 32), on: Reading(82, 34)),
            Drag("around both toolbar buttons", .border, around: CGRect(x: 36, y: 108, width: 168, height: 32), margin: 6,
                 off: Reading(166, 30), on: Reading(168, 32)),
        ]
    )

    /// Cards on a page of the opposite tone. Their 1px border has a color between the card's and
    /// the page's, so across it the color only moves one way: card, border, page.
    static let contrast = Scene(
        name: "contrast",
        size: CGSize(width: 720, height: 200),
        background: [Box(0, 0, 360, 200, .solid(pageLight)), Box(360, 0, 360, 200, .solid(pageDark))],
        boxes: [
            Box(24, 24, 208, 80, .solid(cardDark), border: (1, edgeDark)),                     // inside: 206 × 78
            Box(272, 24, 64, 80, .solid(cardDark), border: (1, edgeDark)),                     // 40 right of the first
            Box(24, 128, 120, 40, .solid(blue), border: (1, RGB(130, 170, 242)), radius: 8),   // a lighter ring
            Box(384, 24, 208, 80, .solid(.white), border: (1, edgeLight)),
            Box(632, 24, 64, 80, .solid(.white), border: (1, edgeLight)),
            Box(384, 128, 120, 40, .solid(blue), border: (1, RGB(48, 92, 178)), radius: 8),    // a darker ring
        ],
        probes: [
            Probe("dark card on a light page", .border, at: 128, 64,
                  off: Reading(206, 78), on: Reading(208, 80)),
            Probe("gap between two dark cards on a light page", .border, at: 252, 64,
                  off: Reading(40, 200), on: Reading(40, 200)),
            Probe("blue button with a lighter border, on a light page", .border, at: 84, 148,
                  off: Reading(118, 38), on: Reading(120, 40)),
            Probe("white card on a dark page", .border, at: 488, 64,
                  off: Reading(206, 78), on: Reading(208, 80)),
            Probe("gap between two white cards on a dark page", .border, at: 612, 64,
                  off: Reading(40, 200), on: Reading(40, 200)),
            Probe("blue button with a darker border, on a dark page", .border, at: 444, 148,
                  off: Reading(118, 38), on: Reading(120, 40)),
        ],
        drags: [
            Drag("around the dark card on a light page", .border, around: CGRect(x: 24, y: 24, width: 208, height: 80),
                 off: Reading(206, 78), on: Reading(208, 80)),
            Drag("around the white card on a dark page", .border, around: CGRect(x: 384, y: 24, width: 208, height: 80),
                 off: Reading(206, 78), on: Reading(208, 80)),
        ],
        // One pixel between two colors is anti-aliasing, so such a border takes two pixels a point
        needs: [.retina]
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
                  off: Reading(126, 38), on: Reading(128, 40)),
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
                  off: Reading(198, 98), on: Reading(200, 100)),
            Probe("gap between two bordered cards with shadows", .shadow, at: 252, 90,
                  off: Reading(24, 300), on: Reading(24, 300)),
            // across: nothing but the page and the ends of shadows, screen edge to screen edge
            Probe("page between two stacked bordered cards with shadows", .shadow, at: 140, 152,
                  off: Reading(720, 24), on: Reading(720, 24)),
            Probe("rounded bordered card with a strong shadow", .shadow, at: 364, 214,
                  off: Reading(198, 98), on: Reading(200, 100)),
            Probe("bordered card with an even shadow", .shadow, at: 592, 90,
                  off: Reading(174, 98), on: Reading(176, 100)),
            Probe("bordered card with a large shadow", .shadow, at: 592, 214,
                  off: Reading(174, 98), on: Reading(176, 100)),
        ],
        drags: [
            Drag("around a bordered card with a tight shadow", .shadow, around: CGRect(x: 40, y: 40, width: 200, height: 100),
                 off: Reading(198, 98), on: Reading(200, 100)),
            Drag("around a bordered card with an even shadow", .shadow, around: CGRect(x: 504, y: 40, width: 176, height: 100), margin: 16,
                 off: Reading(174, 98), on: Reading(176, 100)),
        ],
        // A border is told from the shadow behind it by being exactly one color for a point: that
        // takes two pixels a point, and pixels the capture hasn't dithered
        needs: [.retina, .cleanPixels]
    )

    /// Text on cards, buttons and table rows. Every reading here is the box the text sits in.
    static let text = Scene(
        name: "text",
        size: CGSize(width: 720, height: 320),
        background: [Box(0, 0, 720, 320, .solid(pageLight)), Box(356, 204, 364, 116, .solid(pageDark))],
        boxes: [
            Box(24, 24, 320, 168, .solid(.white), border: (1, edgeLight)),             // card, inside: 318 × 166
            Box(368, 24, 136, 40, .solid(blue)),
            Box(528, 24, 120, 40, .solid(.white), border: (1, edgeControl)),           // inside: 118 × 38
            Box(368, 88, 328, 105, .solid(.white), border: (1, edgeLight)),            // table, inside: 326 × 103
            Box(369, 140, 326, 1, .solid(edgeLight)),                                  // between its two rows, 51 tall each
            Box(24, 216, 320, 80, .vertical(RGB(88, 150, 255), RGB(40, 100, 220))),
            Box(368, 216, 328, 80, .solid(cardDark), border: (1, edgeDark)),           // inside: 326 × 78
        ],
        labels: [
            Label("Billing", 40, 36, ink, size: 15, bold: true),
            Label("Invoices are sent on the first of the month", 40, 64, ink),
            Label("and are due within thirty days. Late", 40, 84, ink),
            Label("payments get one reminder, then a second", 40, 104, ink),
            Label("with the account manager in copy.", 40, 124, ink),
            Label("Save changes", 389, 34, .white, bold: true),
            Label("Cancel", 566, 34, ink),
            Label("Acme Inc.", 384, 105, ink),
            Label("Paid", 520, 105, ink),
            Label("$1,200.00", 616, 105, ink),
            Label("Globex", 384, 157, ink),
            Label("Due", 520, 157, ink),
            Label("$860.00", 616, 157, ink),
            Label("Upgrade to the team plan", 44, 246, .white, size: 15, bold: true),
            Label("Shared inboxes, roles and an audit log.", 384, 246, inkLight),
        ],
        probes: [
            // In the card's left padding, level with the paragraph's second line
            Probe("card, across a line of its paragraph", .text, at: 31, 94,
                  off: Reading(318, 166), on: Reading(320, 168)).throughText(across: true),
            Probe("card, up through the four lines of its paragraph", .text, at: 180, 170,
                  off: Reading(318, 166), on: Reading(320, 168)).throughText(down: true),
            Probe("cursor on a letter of the paragraph", .text, at: 120, 114,
                  off: Reading(318, 166), on: Reading(320, 168)).throughText(across: true),
            Probe("solid button, across its label", .text, at: 377, 44, 136, 40).throughText(across: true),
            Probe("bordered button, across its label", .text, at: 540, 44,
                  off: Reading(118, 38), on: Reading(120, 40)).throughText(across: true),
            Probe("bordered button, down through its label", .text, at: 588, 29,
                  off: Reading(118, 38), on: Reading(120, 40)).throughText(down: true),
            // up: the table's own border, which counts. down: the line between its rows, which doesn't
            Probe("table row, across its three cells", .text, at: 375, 115,
                  off: Reading(326, 51), on: Reading(328, 52)).throughText(across: true),
            Probe("second table row, down through a cell", .text, at: 533, 148,
                  off: Reading(326, 51), on: Reading(328, 52)).throughText(down: true),
            // A gentle gradient is one ground: the line passes
            Probe("gradient banner, across its label", .text, at: 33, 256, 320, 80).throughText(across: true),
            Probe("dark card, across its label", .text, at: 375, 256,
                  off: Reading(326, 78), on: Reading(328, 80)).throughText(across: true),
        ],
        drags: [
            Drag("around the solid button with its label", .text, around: CGRect(x: 368, y: 24, width: 136, height: 40), margin: 8, 136, 40),
            Drag("around the bordered button with its label", .text, around: CGRect(x: 528, y: 24, width: 120, height: 40), margin: 8,
                 off: Reading(118, 38), on: Reading(120, 40)),
        ]
    )

    /// Icons, and what looks like them. A small mark on one ground is ink like a letter, whatever
    /// it is: a folder, a plus, a checkbox. A plain filled square or circle is a box. So is a
    /// badge around a label, and a cell of a grid. The text finder's boxes here are as Vision
    /// draws them: into the icon beside a label, out of the badge around one.
    static let marks = Scene(
        name: "marks",
        size: CGSize(width: 720, height: 280),
        background: [Box(0, 0, 720, 280, .solid(pageLight))],
        boxes: [
            Box(24, 24, 320, 120, .solid(.white), border: (1, edgeLight)),             // list, inside: 318 × 118
            Box(368, 24, 328, 44, .solid(.white), border: (1, edgeLight)),             // toolbar, inside: 326 × 42
            Box(512, 38, 16, 16, .solid(blue), radius: 3),                             // a swatch: a box
            Box(544, 42, 8, 8, .solid(RGB(34, 160, 90)), radius: 4),                   // a dot: a box
            Box(368, 92, 328, 76, .solid(.white), border: (1, edgeLight)),             // headline card, inside: 326 × 74
            Box(24, 168, 81, 41, .solid(.white), border: (1, edgeLight)),              // grid: 4 × 2 cells of 19 × 19
            Box(44, 169, 1, 39, .solid(edgeLight)), Box(64, 169, 1, 39, .solid(edgeLight)), Box(84, 169, 1, 39, .solid(edgeLight)),
            Box(25, 188, 79, 1, .solid(edgeLight)),
            Box(128, 168, 216, 41, .solid(.white), border: (1, edgeLight)),            // badge card, inside: 214 × 39
            Box(144, 178, 52, 20, .solid(RGB(220, 245, 228)), radius: 3),              // the badge
            // A striped banner, 2-point stripes: nothing on it sits on one ground
            Box(128, 232, 216, 24, .solid(.gray(245))),
            Box(128, 234, 216, 2, .solid(.gray(225))), Box(128, 238, 216, 2, .solid(.gray(225))), Box(128, 242, 216, 2, .solid(.gray(225))),
            Box(128, 246, 216, 2, .solid(.gray(225))), Box(128, 250, 216, 2, .solid(.gray(225))), Box(128, 254, 216, 2, .solid(.gray(225))),
        ],
        marks: [
            // List: a folder (a tab on a body), a sheet (an outline), a ticked box
            Box(40, 41, 7, 3, .solid(RGB(84, 174, 255))), Box(40, 43, 16, 11, .solid(RGB(84, 174, 255))),
            Box(41, 68, 13, 16, .solid(.white), border: (1, .gray(90)), radius: 2),
            Box(40, 96, 16, 16, .solid(blue), radius: 3), Box(44, 102, 8, 4, .solid(.white)),
            // Toolbar: a plus, a menu, an empty checkbox, three dots
            Box(384, 45, 16, 2, .solid(ink)), Box(391, 38, 2, 16, .solid(ink)),
            Box(416, 40, 16, 2, .solid(ink)), Box(416, 45, 16, 2, .solid(ink)), Box(416, 50, 16, 2, .solid(ink)),
            Box(448, 38, 16, 16, .solid(.white), border: (1, .gray(110)), radius: 3),
            Box(482, 39, 3, 3, .solid(ink)), Box(482, 45, 3, 3, .solid(ink)), Box(482, 51, 3, 3, .solid(ink)),
        ],
        labels: [
            // Its box starts in the middle of the folder
            Label("Documents", 64, 38, ink, spare: (14, 1, 2, 1)),
            Label("Notes.txt", 64, 66, ink),
            Label("Remember me", 64, 94, ink),
            // Letters too large to be taken for icons: the finder's box says they are text
            Label("Save", 392, 116, ink, size: 48, bold: true),
            // Its box is taller than the badge it sits in
            Label("Paid", 154, 178, RGB(22, 101, 52), size: 13, spare: (2, 3, 2, 3)),
            Label("Stays", 150, 234, blue, bold: true),
        ],
        probes: [
            Probe("list, across a folder and its label", .text, at: 31, 48,
                  off: Reading(318, 118), on: Reading(320, 120)).throughText(across: true),
            Probe("list, down through its three icons", .text, at: 48, 30,
                  off: Reading(318, 118), on: Reading(320, 120)).throughText(down: true),
            Probe("cursor on the folder", .text, at: 48, 49,
                  off: Reading(318, 118), on: Reading(320, 120)).throughText(across: true, down: true),
            Probe("cursor in the ticked box", .text, at: 42, 99,
                  off: Reading(318, 118), on: Reading(320, 120)).throughText(across: true, down: true),
            // left: the toolbar's inside edge at 369. right: through four icons to the swatch at 512
            Probe("toolbar, across its icons to the swatch", .text, at: 376, 46,
                  off: Reading(143, 42), on: Reading(144, 44)).throughText(across: true),
            Probe("cursor in the empty checkbox", .text, at: 456, 46,
                  off: Reading(143, 42), on: Reading(144, 44)).throughText(across: true, down: true),
            Probe("inside the swatch", .flat, at: 520, 46, 16, 16),
            // The swatch ends at 528, the dot starts at 544
            Probe("between the swatch and the dot", .flat, at: 536, 46,
                  off: Reading(16, 42), on: Reading(16, 44)),
            // left: the dot ends at 552. right: the toolbar's inside edge at 695
            Probe("toolbar, right of the dot", .flat, at: 600, 46,
                  off: Reading(143, 42), on: Reading(144, 44)),
            Probe("headline card, across its headline", .text, at: 378, 130,
                  off: Reading(326, 74), on: Reading(328, 76)).throughText(across: true),
            Probe("a cell of the grid", .border, at: 54, 178,
                  off: Reading(19, 19), on: Reading(19, 20)),
            // left: the card's inside edge at 129. right: the badge at 144
            Probe("badge card, left of the badge", .flat, at: 136, 188,
                  off: Reading(15, 39), on: Reading(16, 41)),
            Probe("badge, across its label", .text, at: 150, 188, 52, 20).throughText(across: true),
            // Along one stripe: the line stops at the label, as it would with text counting
            Probe("striped banner, across its label", .text, at: 136, 245, 216, 2).throughText(across: true, stays: true),
        ],
        drags: [
            Drag("around the folder", .text, around: CGRect(x: 40, y: 41, width: 16, height: 13), margin: 5, 16, 13),
            Drag("around the swatch", .flat, around: CGRect(x: 512, y: 38, width: 16, height: 16), margin: 6, 16, 16),
            Drag("around the badge", .text, around: CGRect(x: 144, y: 178, width: 52, height: 20), margin: 6, 52, 20),
        ]
    )
}
