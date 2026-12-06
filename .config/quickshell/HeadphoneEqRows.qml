// Settings → AUDIO: the headphone EQ's on / off and the bass shelf on top of it (HeadphoneEq.qml, alchemos-eq).
// Its own file so the skin check renders the same rows (tools/skincheck: audio-eq).
import QtQuick

Column {
    id: rows
    // AutoEq correction for the WH-1000XM4, only while it's the output
    Toggle {
        width: rows.width
        label: "Headphone EQ"
        hint: HeadphoneEq.hint
        checked: HeadphoneEq.enabled
        onToggled: HeadphoneEq.toggle()
    }
    // the user's bass: a 105 Hz low shelf, 0 … +10 dB in 1 dB steps
    Stepper {
        width: rows.width
        label: "Bass"
        hint: HeadphoneEq.bassHint
        valueText: (HeadphoneEq.bass > 0 ? "+" : "") + HeadphoneEq.bass + " dB"
        onDec: HeadphoneEq.setBass(HeadphoneEq.bass - 1)
        onInc: HeadphoneEq.setBass(HeadphoneEq.bass + 1)
    }
}
