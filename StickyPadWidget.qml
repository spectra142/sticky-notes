import QtQuick
import Quickshell
import Quickshell.Io
import qs.sdk

Widget {
    id: root

    // Set by the widget's own settings in serpantinum-plugin.json.
    property string peelStyle: "roll"
    property string widgetId: ""

    readonly property bool inputPassthrough: true
    readonly property Item inputItem: hitArea
    property bool wantsKeyboardFocus: !root.previewMode

    minWidth: plugin.s(120)
    minHeight: plugin.s(140)
    maxWidth: plugin.s(900)
    maxHeight: plugin.s(900)
    minAspect: 0.45
    maxAspect: 1.8

    FontLoader { id: latinFont; source: plugin.dir + "fonts/Kalam-Regular.ttf" }
    FontLoader { id: arabicFont; source: plugin.dir + "fonts/ArefRuqaa-Regular.ttf" }

    function mixColor(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t,
                       1.0);
    }
    function luminance(c) {
        return 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;
    }

    readonly property bool darkTheme: luminance(plugin.theme.surface1) < 0.5
    readonly property color paperColor: mixColor(plugin.theme.surface1, plugin.theme.yellow, 0.06)
    readonly property color backColor: mixColor(paperColor, plugin.theme.text, 0.14)
    readonly property color glueColor: darkTheme ? Qt.darker(paperColor, 1.14) : Qt.darker(paperColor, 1.07)
    readonly property color edgeColor: darkTheme ? Qt.darker(paperColor, 1.35) : Qt.darker(paperColor, 1.16)
    readonly property color inkColor: plugin.theme.text
    readonly property real shadowStrength: darkTheme ? 0.58 : 0.30

    readonly property real sideMargin: plugin.s(14)
    readonly property real topSpace: plugin.s(74)
    readonly property real bottomSpace: plugin.s(20)
    readonly property real sheet: Math.max(plugin.s(48),
        Math.min(root.width - sideMargin * 2, root.height - topSpace - bottomSpace))
    readonly property real sheetX: (root.width - sheet) * 0.5
    readonly property real sheetY: topSpace + (root.height - topSpace - bottomSpace - sheet) * 0.5

    readonly property real stagePad: root.peelStyle === "flip" ? 1.05 : 0.28
    readonly property real stageX: sheetX - sheet * stagePad
    readonly property real stageY: sheetY - sheet * stagePad
    readonly property real stageW: sheet * (1.0 + stagePad * 2.0)
    readonly property real stageH: stageW

    // ---- note text -------------------------------------------------------
    property bool isEditing: false
    property string noteText: ""
    property string editText: ""
    property string lastGoodEdit: ""
    property bool adjustingText: false
    property real textSize: Math.max(plugin.s(10), root.sheet * 0.07)

    readonly property real textPadX: root.sheet * 0.085
    readonly property real textPadTop: root.sheet * 0.13
    readonly property real textPadBottom: root.sheet * 0.09
    readonly property real textAreaW: Math.max(10, root.sheet - textPadX * 2)
    readonly property real textAreaH: Math.max(10, root.sheet - textPadTop - textPadBottom)
    readonly property real maxTextSize: Math.max(plugin.s(16), root.sheet * 0.075)
    readonly property real minTextSize: Math.max(plugin.s(9), root.sheet * 0.032)
    readonly property real clickSlop: 8

    readonly property bool arabicNote: /[\u0600-\u06FF]/.test(root.noteText)
    readonly property bool arabicDraft: /[\u0600-\u06FF]/.test(root.editText)

    // ---- peel state ------------------------------------------------------
    property real peel: 0.0
    property real peelVel: 0.0
    property real peelTarget: 0.0
    property bool pressed: false
    property bool settling: false
    property bool tearing: false
    property real tearOpacity: 1.0
    property real tearOffsetY: 0.0
    property real tearRotation: 0.0

    property real pointerX: 0.0
    property real pointerY: 0.0
    property real lastPointerX: 0.0
    property real lastPointerY: 0.0
    property real grabX: 0.0
    property real grabY: 0.0
    property real basePeel: 0.0
    property real sagAccum: 0.0
    property real dirX: 0.0
    property real dirY: -1.0
    property real baseDirX: 0.0
    property real baseDirY: -1.0

    readonly property real sagRate: 0.04
    readonly property real tearThreshold: 0.94
    readonly property real grabBand: Math.max(plugin.s(28), root.sheet * 0.17)

    function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

    function normDir(x, y) {
        let len = Math.sqrt(x * x + y * y);
        if (len < 1e-5) return { x: 0.0, y: -1.0 };
        return { x: x / len, y: y / len };
    }

    // Projection length of the square along a unit peel normal.
    function spanForDir(dx, dy) {
        let a = 0.0;
        let b = dx;
        let c = dy;
        let d = dx + dy;
        return Math.max(a, b, c, d) - Math.min(a, b, c, d);
    }

    function isOnPad(sx, sy) {
        return sx >= 0.0 && sx <= root.sheet && sy >= 0.0 && sy <= root.sheet;
    }

    // Any point on the pad starts a peel; the nearest free side is only the
    // provisional direction until the pointer has moved.
    function grabSpec(sx, sy) {
        if (!root.isOnPad(sx, sy)) return null;
        let nx = sx / root.sheet;
        let ny = sy / root.sheet;
        let corner = 0.22;
        if (ny > 1.0 - corner && nx < corner)
            return { x: 0.70710678, y: -0.70710678 };
        if (ny > 1.0 - corner && nx > 1.0 - corner)
            return { x: -0.70710678, y: -0.70710678 };
        let dBottom = 1.0 - ny;
        let dLeft = nx;
        let dRight = 1.0 - nx;
        if (dBottom <= dLeft && dBottom <= dRight)
            return { x: 0.0, y: -1.0 };
        if (dLeft <= dRight)
            return { x: 1.0, y: 0.0 };
        return { x: -1.0, y: 0.0 };
    }

    function isFreeEdge(sx, sy) {
        return root.isOnPad(sx, sy);
    }

    // The peel normal follows the drag direction freely: drag right peels from
    // the left, drag left peels from the right, drag up from the bottom.
    function targetDirFor(dx, dy) {
        let len = Math.sqrt(dx * dx + dy * dy);
        if (len < 6.0) return { x: root.baseDirX, y: root.baseDirY };
        return root.normDir(dx, dy);
    }

    // ---- note editing / persistence -------------------------------------
    function measureHeight(t, size) {
        measure.font.family = /[\u0600-\u06FF]/.test(t) ? "Aref Ruqaa" : "Kalam";
        measure.text = t;
        measure.font.pixelSize = size;
        return measure.contentHeight;
    }

    function textFitsAt(t, size) {
        return root.measureHeight(t, size) <= root.textAreaH + 0.5;
    }

    function fitSize(t) {
        if (!t || t.length === 0) return root.maxTextSize;
        if (root.textFitsAt(t, root.maxTextSize)) return root.maxTextSize;
        if (!root.textFitsAt(t, root.minTextSize)) return root.minTextSize;
        let lo = root.minTextSize;
        let hi = root.maxTextSize;
        for (let i = 0; i < 8; i++) {
            let mid = (lo + hi) * 0.5;
            if (root.textFitsAt(t, mid)) lo = mid;
            else hi = mid;
        }
        return lo;
    }

    function updateTextSize() {
        let t = root.isEditing ? root.editText : root.noteText;
        root.textSize = root.fitSize(t);
    }

    function refreshInk() {
        inkSource.scheduleUpdate();
        Qt.callLater(() => inkSource.scheduleUpdate());
    }

    function scheduleSave() {
        saveTimer.restart();
    }

    function saveStateNow() {
        saveTimer.stop();
        let t = root.isEditing ? root.editText : root.noteText;
        stateFile.setText(JSON.stringify({ "text": t }));
    }

    function startEditing() {
        if (root.isEditing || root.previewMode || root.tearing) return;
        root.editText = root.noteText;
        root.lastGoodEdit = root.noteText;
        root.adjustingText = true;
        editor.text = root.noteText;
        editor.cursorPosition = editor.text.length;
        root.adjustingText = false;
        root.isEditing = true;
        root.updateTextSize();
        Qt.callLater(() => {
            if (root.isEditing) {
                editor.forceActiveFocus();
                try {
                    if (root.Window && root.Window.window && root.Window.window.requestActivate) root.Window.window.requestActivate();
                } catch (e) {}
            }
        });
        focusRetry.restart();
    }

    function onEditorTextChanged() {
        if (root.adjustingText) return;
        let t = editor.text;
        if (root.textFitsAt(t, root.minTextSize)) {
            root.editText = t;
            root.lastGoodEdit = t;
            root.updateTextSize();
            root.scheduleSave();
        } else {
            root.adjustingText = true;
            let pos = editor.cursorPosition;
            editor.text = root.lastGoodEdit;
            editor.cursorPosition = Math.max(0, Math.min(pos - 1, editor.text.length));
            root.adjustingText = false;
        }
    }

    function saveEditing() {
        if (!root.isEditing) return;
        let t = editor.text;
        root.noteText = t;
        root.editText = t;
        root.lastGoodEdit = t;
        root.isEditing = false;
        root.updateTextSize();
        root.refreshInk();
        root.saveStateNow();
    }

    function cancelEditing() {
        if (!root.isEditing) return;
        root.editText = root.noteText;
        root.isEditing = false;
        root.updateTextSize();
        root.refreshInk();
        root.saveStateNow();
    }

    function archiveNote(t) {
        if (!t || t.trim() === "") return;
        historyFile.reload();
        historyFile.waitForJob();
        let old = "";
        try { old = historyFile.text() || ""; } catch (e) { old = ""; }
        let stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd HH:mm");
        let entry = "## " + stamp + "\n\n" + t + "\n\n---\n\n";
        historyFile.setText(old + entry);
        historyFile.waitForJob();
    }

    function beginGrab(px, py) {
        if (root.tearing || root.previewMode) return;
        let atRest = root.peel < 0.008;
        if (atRest) {
            let spec = root.grabSpec(px, py);
            if (!spec) return;
            root.baseDirX = spec.x;
            root.baseDirY = spec.y;
            root.dirX = spec.x;
            root.dirY = spec.y;
        } else {
            // Grabbing a falling sheet: keep its current direction and continue.
            root.baseDirX = root.dirX;
            root.baseDirY = root.dirY;
        }
        root.pressed = true;
        root.settling = false;
        root.peelTarget = root.peel;
        root.peelVel = 0.0;
        root.grabX = px;
        root.grabY = py;
        root.basePeel = root.peel;
        root.sagAccum = 0.0;
        root.pointerX = px;
        root.pointerY = py;
        root.lastPointerX = px;
        root.lastPointerY = py;
    }

    function endGrab() {
        if (!root.pressed) return;
        root.pressed = false;
        root.peelTarget = 0.0;
        if (root.tearing) return;
        let dragDist = Math.sqrt((root.pointerX - root.grabX) * (root.pointerX - root.grabX)
                               + (root.pointerY - root.grabY) * (root.pointerY - root.grabY));
        if (dragDist < root.clickSlop && root.peel < 0.02) {
            root.startEditing();
            return;
        }
        if (root.peel >= root.tearThreshold) {
            root.startTear();
        } else if (root.peel > 0.0005) {
            root.settling = true;
        } else {
            root.peel = 0.0;
            root.peelVel = 0.0;
        }
    }

    function startTear() {
        if (root.tearing) return;
        root.tearing = true;
        root.pressed = false;
        root.settling = false;
        root.peel = 1.0;
        root.peelTarget = 1.0;
        root.peelVel = 0.0;
        root.tearOpacity = 1.0;
        root.tearOffsetY = 0.0;
        root.tearRotation = 0.0;
        tearAnim.restart();
    }

    function finishTear() {
        root.tearing = false;
        root.peel = 0.0;
        root.peelVel = 0.0;
        root.peelTarget = 0.0;
        root.tearOpacity = 1.0;
        root.tearOffsetY = 0.0;
        root.tearRotation = 0.0;
        root.dirX = 0.0;
        root.dirY = -1.0;
        root.baseDirX = 0.0;
        root.baseDirY = -1.0;
        let oldNote = root.noteText;
        root.archiveNote(oldNote);
        root.noteText = "";
        root.editText = "";
        root.lastGoodEdit = "";
        root.isEditing = false;
        root.updateTextSize();
        root.refreshInk();
        root.saveStateNow();
    }

    function stepPhysics(dt) {
        if (dt <= 0) return;

        if (root.pressed) {
            let dx = root.pointerX - root.grabX;
            let dy = root.pointerY - root.grabY;

            let dragDist = Math.sqrt(dx * dx + dy * dy);
            if (dragDist < root.clickSlop) {
                root.peelTarget = root.basePeel;
            } else {
                let td = root.targetDirFor(dx, dy);
                let curAng = Math.atan2(root.dirY, root.dirX);
                let tgtAng = Math.atan2(td.y, td.x);
                let dAng = tgtAng - curAng;
                while (dAng > Math.PI) dAng -= 2.0 * Math.PI;
                while (dAng < -Math.PI) dAng += 2.0 * Math.PI;
                let ang = curAng + dAng * (1.0 - Math.exp(-dt * 12.0));
                root.dirX = Math.cos(ang);
                root.dirY = Math.sin(ang);

                let moved = Math.abs(root.pointerX - root.lastPointerX)
                          + Math.abs(root.pointerY - root.lastPointerY);
                if (moved > 0.05) {
                    root.lastPointerX = root.pointerX;
                    root.lastPointerY = root.pointerY;
                } else {
                    // holding still: the paper slowly sags back down
                    root.sagAccum = Math.min(0.75, root.sagAccum + root.sagRate * dt);
                }

                let L = root.spanForDir(root.dirX, root.dirY);
                let pull = Math.max(1.0, L * root.sheet * 0.68);
                let projection = dx * root.dirX + dy * root.dirY;
                root.peelTarget = root.clamp(root.basePeel + projection / pull - root.sagAccum, 0.0, 1.0);
            }

            let k = 100.0;
            let c = 16.5;
            let a = k * (root.peelTarget - root.peel) - c * root.peelVel;
            root.peelVel += a * dt;
            root.peel += root.peelVel * dt;

            if (root.peel < 0.0) {
                root.peel = 0.0;
                root.peelVel = Math.max(0.0, root.peelVel) * 0.2;
            } else if (root.peel > 1.0) {
                root.peel = 1.0;
                root.peelVel = Math.min(0.0, root.peelVel) * 0.2;
            }

            if (root.peel >= root.tearThreshold && root.peelTarget >= root.tearThreshold - 0.012) {
                root.startTear();
            }
        } else if (root.settling) {
            let k = 168.0;
            let c = 15.5;
            let a = k * (0.0 - root.peel) - c * root.peelVel;
            root.peelVel += a * dt;
            root.peel += root.peelVel * dt;

            if (root.peel <= 0.0) {
                root.peel = 0.0;
                if (root.peelVel < -0.12) {
                    root.peelVel = -root.peelVel * 0.26;
                } else {
                    root.peelVel = 0.0;
                    root.settling = false;
                }
            }
            if (root.peel < 0.0006 && Math.abs(root.peelVel) < 0.006) {
                root.peel = 0.0;
                root.peelVel = 0.0;
                root.settling = false;
            }
        }
    }

    FrameAnimation {
        running: root.visible && !root.previewMode && (root.pressed || root.settling)
        onTriggered: root.stepPhysics(Math.min(frameTime, 0.05))
    }

    ParallelAnimation {
        id: tearAnim
        NumberAnimation {
            target: root
            property: "tearOpacity"
            from: 1.0
            to: 0.0
            duration: 760
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: root
            property: "tearOffsetY"
            from: 0.0
            to: -root.sheet * 0.22
            duration: 760
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: root
            property: "tearRotation"
            from: 0.0
            to: -4.0
            duration: 760
            easing.type: Easing.OutCubic
        }
        onFinished: root.finishTear()
    }

    // ---- visual ----------------------------------------------------------

    // Soft shadow under the pad and its stack.
    ShaderEffect {
        x: root.sheetX - plugin.s(26)
        y: root.sheetY - plugin.s(26) + plugin.s(7)
        width: root.sheet + plugin.s(52)
        height: root.sheet + plugin.s(52)

        property vector2d itemSize: Qt.vector2d(width, height)
        property vector2d rectSize: Qt.vector2d(root.sheet + plugin.s(4), root.sheet + plugin.s(9))
        property real blur: plugin.s(17)
        property real radius: plugin.s(4)
        property color color: Qt.rgba(0.0, 0.0, 0.0, root.shadowStrength)

        fragmentShader: "shadow.frag.qsb"
        onStatusChanged: if (status === ShaderEffect.Error) plugin.log.error("shadow shader: " + log)
    }

    // The few sheets underneath: only their edges show.
    Repeater {
        model: 3

        Rectangle {
            required property int index
            x: root.sheetX + (index + 1) * plugin.s(1.4)
            y: root.sheetY + (index + 1) * plugin.s(2.7)
            width: root.sheet
            height: root.sheet
            radius: plugin.s(3)
            color: root.mixColor(root.paperColor, root.edgeColor, 0.42 + 0.14 * index)
            border.width: 1
            border.color: root.edgeColor
        }
    }

    // The blank sheet that becomes the new note after a tear.
    ShaderEffect {
        x: root.sheetX
        y: root.sheetY
        width: root.sheet
        height: root.sheet

        property vector2d itemSize: Qt.vector2d(width, height)
        property real sheetPx: root.sheet
        property real radius: plugin.s(3)
        property real glueH: 0.08
        property color paperColor: root.paperColor
        property color glueColor: root.glueColor
        property color edgeColor: root.edgeColor

        fragmentShader: "paper.frag.qsb"
        onStatusChanged: if (status === ShaderEffect.Error) plugin.log.error("paper shader: " + log)
    }

    // The top sheet, with the roll/peel shader.
    Item {
        id: stage
        x: root.stageX
        y: root.stageY + root.tearOffsetY
        width: root.stageW
        height: root.stageH
        opacity: root.tearOpacity
        rotation: root.tearRotation
        transformOrigin: Item.Center

        ShaderEffect {
            anchors.fill: parent

            property vector2d itemSize: Qt.vector2d(width, height)
            property real sheetPx: root.sheet
            property real radius: plugin.s(3)
            property real glueH: 0.08
            property real peel: root.peel
            property real pad: root.stagePad
            property real dirX: root.dirX
            property real dirY: root.dirY
            property real useInk: root.isEditing ? 0.0 : (root.noteText.length > 0 ? 1.0 : 0.0)
            property color paperColor: root.paperColor
            property color backColor: root.backColor
            property color glueColor: root.glueColor
            property color edgeColor: root.edgeColor
            property color shadowColor: Qt.rgba(0.0, 0.0, 0.0, root.shadowStrength)
            property variant inkTex: inkSource

            fragmentShader: root.peelStyle === "flip" ? "peel_flip.frag.qsb" : "peel.frag.qsb"
            onStatusChanged: if (status === ShaderEffect.Error) plugin.log.error("peel shader: " + log)
        }
    }

    // The written note, rendered into the paper shader's ink texture.
    Item {
        id: frontFace
        width: root.sheet
        height: root.sheet
        visible: true

        Text {
            x: root.textPadX
            y: root.textPadTop
            width: root.textAreaW
            height: root.textAreaH
            text: root.noteText
            visible: root.noteText.length > 0
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: root.arabicNote ? "Aref Ruqaa" : "Kalam"
            font.pixelSize: root.textSize
            color: root.inkColor
            horizontalAlignment: root.arabicNote ? Text.AlignRight : Text.AlignLeft
            verticalAlignment: Text.AlignTop
            clip: true
        }
    }

    // Hidden measure used to shrink the text to fit the paper.
    Text {
        id: measure
        visible: false
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        width: root.textAreaW
        font.family: "Kalam"
        font.pixelSize: root.textSize
    }

    ShaderEffectSource {
        id: inkSource
        sourceItem: frontFace
        width: Math.max(1, Math.round(root.sheet))
        height: Math.max(1, Math.round(root.sheet))
        live: false
        hideSource: true
        recursive: true
        textureSize: Qt.size(width, height)
        visible: false
    }

    FileView {
        id: stateFile
        path: root.widgetId === "" ? "" : plugin.dataDir + "/" + root.widgetId + ".json"
        preload: true
        atomicWrites: true
        printErrors: false
        watchChanges: false
        onLoaded: {
            try {
                let d = JSON.parse(text());
                if (d && typeof d.text === "string") {
                    root.noteText = d.text;
                    root.editText = d.text;
                    root.lastGoodEdit = d.text;
                    root.updateTextSize();
                    root.refreshInk();
                }
            } catch (e) {
                plugin.log.warn("state parse: " + e);
            }
        }
        onLoadFailed: {
            root.noteText = "";
            root.editText = "";
            root.lastGoodEdit = "";
            root.updateTextSize();
            root.refreshInk();
        }
    }

    FileView {
        id: historyFile
        path: plugin.dataDir + "/history.md"
        atomicWrites: true
        printErrors: false
        watchChanges: false
    }

    Timer {
        id: saveTimer
        interval: 250
        repeat: false
        onTriggered: root.saveStateNow()
    }

    Timer {
        id: focusRetry
        interval: 90
        repeat: false
        onTriggered: {
            if (!root.isEditing) return;
            editor.forceActiveFocus();
            try {
                if (root.Window && root.Window.window && root.Window.window.requestActivate) root.Window.window.requestActivate();
            } catch (e) {}
            try {
                if (root.Window && root.Window.window && root.Window.window.requestActivate) root.Window.window.requestActivate();
            } catch (e) {}
        }
    }

    // The slightly lifted bottom-right corner of the resting sheet.
    ShaderEffect {
        x: root.sheetX + root.sheet * (1.0 - 0.36)
        y: root.sheetY + root.sheet * (1.0 - 0.36)
        width: root.sheet * 0.36
        height: root.sheet * 0.36
        visible: root.peel < 0.06
        opacity: Math.max(0.0, 1.0 - root.peel * 22.0)

        property vector2d itemSize: Qt.vector2d(width, height)
        property real d: 0.70
        property real sheetPx: root.sheet * 0.36
        property color backColor: root.backColor
        property color shadowColor: Qt.rgba(0.0, 0.0, 0.0, root.shadowStrength * 0.95)

        fragmentShader: "corner.frag.qsb"
        onStatusChanged: if (status === ShaderEffect.Error) plugin.log.error("corner shader: " + log)
    }

    // Pointer area: the whole face, growing while held so the drag can leave
    // the pad and keep going.
    Item {
        id: hitArea
        readonly property real expand: root.isEditing ? 4000 : (root.pressed ? root.sheet * 1.6 : 0)
        x: -expand
        y: -expand
        width: root.width + expand * 2
        height: root.height + expand * 2

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            hoverEnabled: true
            enabled: !root.editing && !root.previewMode && !root.tearing
            cursorShape: (root.peel > 0.01 || root.isFreeEdge(root.pointerX, root.pointerY))
                ? Qt.PointingHandCursor : Qt.ArrowCursor

            onPressed: mouse => {
                if (root.isEditing) {
                    root.saveEditing();
                    return;
                }
                root.pointerX = mouse.x + hitArea.x - root.sheetX;
                root.pointerY = mouse.y + hitArea.y - root.sheetY;
                root.lastPointerX = root.pointerX;
                root.lastPointerY = root.pointerY;
                root.beginGrab(root.pointerX, root.pointerY);
            }
            onPositionChanged: mouse => {
                root.pointerX = mouse.x + hitArea.x - root.sheetX;
                root.pointerY = mouse.y + hitArea.y - root.sheetY;
            }
            onReleased: root.endGrab()
            onCanceled: root.endGrab()
        }
    }

    Connections {
        target: root.Window.window
        function onActiveChanged() {
            if (root.Window.window && !root.Window.window.active && root.isEditing) root.saveEditing();
        }
    }

    // The editable sheet, shown only while typing.
    TextEdit {
        id: editor
        x: root.sheetX + root.textPadX
        y: root.sheetY + root.textPadTop
        width: root.textAreaW
        height: root.textAreaH
        visible: root.isEditing
        enabled: root.isEditing
        focus: root.isEditing
        textFormat: TextEdit.PlainText
        wrapMode: TextEdit.Wrap
        selectByMouse: true
        color: root.inkColor
        selectionColor: Qt.rgba(plugin.theme.blue.r, plugin.theme.blue.g, plugin.theme.blue.b, 0.35)
        selectedTextColor: root.inkColor
        font.family: root.arabicDraft ? "Aref Ruqaa" : "Kalam"
        font.pixelSize: root.textSize
        horizontalAlignment: root.arabicDraft ? TextEdit.AlignRight : TextEdit.AlignLeft
        clip: true
        activeFocusOnPress: true
        onTextChanged: root.onEditorTextChanged()
        onActiveFocusChanged: {
            if (!activeFocus && root.isEditing) root.saveEditing();
        }
        Keys.onEscapePressed: event => {
            root.cancelEditing();
            event.accepted = true;
        }
        Keys.onReturnPressed: event => {
            if (event.modifiers & Qt.ShiftModifier) {
                editor.insert(editor.cursorPosition, "\n");
            } else {
                root.saveEditing();
            }
            event.accepted = true;
        }
        Keys.onEnterPressed: event => {
            if (event.modifiers & Qt.ShiftModifier) {
                editor.insert(editor.cursorPosition, "\n");
            } else {
                root.saveEditing();
            }
            event.accepted = true;
        }
    }

    onNoteTextChanged: { root.updateTextSize(); root.refreshInk(); }
    onEditTextChanged: root.updateTextSize()
    onIsEditingChanged: { root.updateTextSize(); root.refreshInk(); }
    onTextSizeChanged: inkSource.scheduleUpdate()
    onInkColorChanged: root.refreshInk()
    onSheetChanged: { root.updateTextSize(); root.refreshInk(); }

    Component.onCompleted: {
        root.updateTextSize();
        root.refreshInk();
    }
}
