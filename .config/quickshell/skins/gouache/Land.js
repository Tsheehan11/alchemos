// the landscape's colours for the preset in use (T = Theme, S = Style)
function colors(T, S) {
    const P = T.primary, Q = T.secondary, m = (a, b, t) => T.mix(a, b, t);
    if (T.night) {                                       // dusk: the far ridges catch the last light, the near ones are dark
        const dusk = t => String(m(T.bg, m(P, "#7f88b6", 0.45), t)), haze = m(T.bg, P, 0.14);
        return {
            top: String(m(T.bg, "#080a12", 0.35)), mid: String(m(T.bg, P, 0.07)), low: String(m(T.bg, m(P, Q, 0.35), 0.34)),
            light: String(m(T.bg, Q, 0.45)), dry: String(m(T.bg, P, 0.4)), sheen: 0.05,
            ridges: [dusk(0.42), dusk(0.3), dusk(0.19), dusk(0.09)],
            mist0: T.css(haze, 0), mist: T.css(haze, 0.45)
        };
    }
    const grey = m(P, "#8a93a8", 0.5);                   // the preset's colour, quieter
    const wash = t => String(m(grey, T.bg, t));
    const mist = m(T.bg, "#ffffff", 0.35);
    return {
        top: String(m(m(P, "#9db4cf", 0.6), "#ffffff", 0.52)), mid: String(m(T.bg, "#ffffff", 0.25)), low: String(m(m(Q, "#ffffff", 0.78), T.bg, 0.35)),
        light: String(m(Q, "#ffffff", 0.7)), dry: dry(T), sheen: 0.16,
        ridges: [wash(0.72), wash(0.6), wash(0.47), wash(0.34)],
        mist0: T.css(mist, 0), mist: T.css(mist, 0.5)
    };
}
// the clock's ring: washes of the preset's colour with a little of its second one
function washes(T) {
    if (T.night) { const n = (c, t) => String(T.mix(c, T.bg, t)); return [n(T.primary, 0.25), n(T.primary, 0.45), n(T.primary, 0.35), n(T.secondary, 0.35), n(T.primary, 0.55)]; }
    const w = (c, t) => String(T.mix(c, "#ffffff", t));
    return [w(T.primary, 0.5), w(T.primary, 0.66), w(T.primary, 0.58), w(T.secondary, 0.62), w(T.primary, 0.72)];
}
// the dry bristle marks and the clouds: white by day, the preset's own pale colour by night
function dry(T) { return T.night ? String(T.mix(T.primary, "#ffffff", 0.25)) : "#ffffff"; }
