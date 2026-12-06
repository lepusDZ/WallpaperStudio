"use strict";

const canvas = document.querySelector("canvas");
const ctx = canvas.getContext("2d");
let phase = 0;
let last = 0;
let scheduled = 0;
let state;

function resize(width = innerWidth, height = innerHeight) {
    const scale = Math.min(devicePixelRatio, 2048 / Math.max(1, width, height));
    canvas.width = Math.max(1, Math.round(width * scale));
    canvas.height = Math.max(1, Math.round(height * scale));
}

function draw(now) {
    scheduled = 0;
    if (!state?.active) return;
    phase += last ? Math.min(now - last, 200) * state.tempo * 0.00022 : 0;
    last = now;
    const w = canvas.width, h = canvas.height;
    ctx.fillStyle = state.warm ? "#291d30" : "#101d30";
    ctx.fillRect(0, 0, w, h);
    for (let i = 0; i < 32; i++) {
        const t = i / 31;
        ctx.strokeStyle = state.warm ? `hsl(${12 + t * 36} 78% 70%)` : `hsl(${185 + t * 45} 62% 66%)`;
        ctx.globalAlpha = 0.3 + 0.5 * Math.sin(t * Math.PI);
        ctx.lineWidth = Math.max(1, h / 580);
        ctx.beginPath();
        for (let j = 0; j <= 160; j++) {
            const x = j / 160;
            const y = 0.18 + 0.59 * t + 0.10 * Math.sin(x * 6 + t * 3 + phase)
                + 0.036 * Math.cos(x * 11 - t * 4 - phase);
            if (j === 0) ctx.moveTo(0, y * h);
            else ctx.lineTo(x * w, y * h);
        }
        ctx.stroke();
    }
    ctx.globalAlpha = 1;
    scheduled = setTimeout(() => draw(performance.now()), 1000 / state.fps);
}

window.wallpaperState = next => {
    if (next?.version !== 1 || !Number.isInteger(next.tempo) || next.tempo < 1 || next.tempo > 4 ||
        typeof next.warm !== "boolean" || next.muted !== true || typeof next.active !== "boolean" ||
        !Number.isInteger(next.fps) || next.fps < 1 || next.fps > 60) return;
    clearTimeout(scheduled);
    if (next.viewport) {
        const {width, height} = next.viewport;
        if (!Number.isFinite(width) || !Number.isFinite(height) || width < 0 || height < 0) return;
        if (width !== state?.viewport?.width || height !== state?.viewport?.height) resize(width, height);
    }
    state = next;
    draw(performance.now());
};
resize();
window.addEventListener("resize", () => resize());
