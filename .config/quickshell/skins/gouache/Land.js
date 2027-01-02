// the landscape's colours for the preset in use (T = Theme, S = Style)
function colors(T, S) {
    const P = T.primary, Q = T.secondary, m = (a, b, t) => T.mix(a, b, t);
    const grey = m(P, "#8a93a8", 0.5);                   // the preset's colour, quieter
    const wash = t => String(m(grey, T.bg, t));
    const mist = m(T.bg, "#ffffff", 0.35);
    return {
        top: String(m(m(P, "#9db4cf", 0.6), "#ffffff", 0.52)), mid: String(m(T.bg, "#ffffff", 0.25)), low: String(m(m(Q, "#ffffff", 0.78), T.bg, 0.35)),
        light: String(m(Q, "#ffffff", 0.7)),
        ridges: [wash(0.72), wash(0.6), wash(0.47), wash(0.34)],
        mist0: T.css(mist, 0), mist: T.css(mist, 0.5)
    };
}
// the clock's ring: washes of the preset's colour with a little of its second one
function washes(T) {
    const w = (c, t) => String(T.mix(c, "#ffffff", t));
    return [w(T.primary, 0.5), w(T.primary, 0.66), w(T.primary, 0.58), w(T.secondary, 0.62), w(T.primary, 0.72)];
}
