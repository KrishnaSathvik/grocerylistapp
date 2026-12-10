import { useEffect, useMemo, useRef } from "react";
import qrcode from "qrcode-generator";
import useDialogKeys from "./useDialogKeys";

// Build a QR code for the link, or return null if it can't be encoded.
// Medium error correction is tried first (more robust to glare/smudges);
// Low is the fallback because it holds roughly 25% more data at the largest
// sizes, which is the difference for long lists.
function buildQR(url) {
  if (!url) return null;
  for (const level of ["M", "L"]) {
    try {
      const qr = qrcode(0, level);
      qr.addData(url);
      qr.make();
      return qr;
    } catch {
      // too long for this level — try the next one
    }
  }
  return null;
}

// Above this many modules the code gets hard to scan at the normal size,
// so it is drawn larger.
const DENSE_MODULES = 81;

export default function QRModal({ url, onClose, onShareLink, onCopyText }) {
  const canvasRef = useRef(null);
  const doneRef = useRef(null);
  const qr = useMemo(() => buildQR(url), [url]);
  const moduleCount = qr ? qr.getModuleCount() : 0;
  const dense = moduleCount > DENSE_MODULES;
  const displaySize = dense ? 268 : 220;

  useDialogKeys(onClose, doneRef);

  useEffect(() => {
    if (!qr || !canvasRef.current) return;
    try {
      const size = qr.getModuleCount();
      const canvas = canvasRef.current;
      // Draw at device resolution so dense codes stay crisp.
      const dpr = Math.min(3, Math.max(1, (typeof window !== "undefined" && window.devicePixelRatio) || 1));
      const scale = Math.max(1, Math.floor((displaySize * dpr) / size));
      const realSize = size * scale;
      canvas.width = realSize;
      canvas.height = realSize;
      const ctx = canvas.getContext("2d");
      if (!ctx) return;
      ctx.fillStyle = "#fff";
      ctx.fillRect(0, 0, realSize, realSize);
      ctx.fillStyle = "#000";
      for (let r = 0; r < size; r++) {
        for (let c = 0; c < size; c++) {
          if (qr.isDark(r, c)) ctx.fillRect(c * scale, r * scale, scale, scale);
        }
      }
    } catch {
      // Drawing failures leave the canvas blank rather than crashing the app.
    }
  }, [qr, displaySize]);

  return (
    <div onClick={onClose} style={{
      position: "fixed", inset: 0, zIndex: 950,
      background: "rgba(0,0,0,.5)", display: "flex",
      alignItems: "center", justifyContent: "center",
      animation: "fadeIn .15s ease", padding: 20,
    }}>
      <div onClick={e => e.stopPropagation()}
        role="dialog" aria-modal="true" aria-labelledby="qr-modal-title" aria-describedby="qr-modal-desc"
        style={{
          width: "100%", maxWidth: 340, background: "var(--paper)",
          borderRadius: 14, padding: "28px 24px 20px",
          boxShadow: "0 8px 32px rgba(0,0,0,.2)",
          animation: "fadeIn .2s ease", textAlign: "center",
        }}>
        <p id="qr-modal-title" style={{ fontSize: 16, fontWeight: 700, color: "var(--ink)", fontFamily: "'DM Sans', sans-serif", marginBottom: 4 }}>
          {qr ? "Scan to import" : "QR code unavailable"}
        </p>

        {qr ? (
          <>
            <p id="qr-modal-desc" style={{ fontSize: 12, color: "var(--ink-muted)", fontFamily: "'DM Sans', sans-serif", marginBottom: 16 }}>
              Opens in Groceries or Safari to import this list
            </p>

            <div style={{
              display: "inline-block", padding: 12, background: "#fff",
              borderRadius: 10, marginBottom: 16, maxWidth: "100%", boxSizing: "border-box",
            }}>
              <canvas ref={canvasRef} role="img" aria-label="QR code for the shared list link"
                style={{ display: "block", borderRadius: 4, width: displaySize, height: displaySize, maxWidth: "100%", imageRendering: "pixelated" }} />
            </div>

            <p style={{
              fontSize: 11, color: "var(--ink-faint)", fontFamily: "'DM Sans', sans-serif",
              marginBottom: 16, wordBreak: "break-all", lineHeight: 1.4,
              maxHeight: 44, overflow: "hidden",
            }}>
              {url}
            </p>
          </>
        ) : (
          <>
            <p id="qr-modal-desc" style={{ fontSize: 13, color: "var(--ink-muted)", fontFamily: "'DM Sans', sans-serif", marginBottom: 16, lineHeight: 1.45 }}>
              This list is too long for a QR code — use Share Link or Copy as Text.
            </p>
            {onShareLink && (
              <button onClick={onShareLink} style={secondaryBtn}>Share Link</button>
            )}
            {onCopyText && (
              <button onClick={onCopyText} style={secondaryBtn}>Copy as Text</button>
            )}
          </>
        )}

        <button ref={doneRef} onClick={onClose} style={{
          width: "100%", padding: "11px", border: "none", cursor: "pointer",
          background: "var(--ink)", color: "var(--paper)", borderRadius: 10,
          fontFamily: "'DM Sans', sans-serif", fontSize: 14, fontWeight: 600,
          transition: "opacity .15s",
        }}>
          Done
        </button>
      </div>
    </div>
  );
}

const secondaryBtn = {
  width: "100%", padding: "10px", cursor: "pointer",
  background: "transparent", color: "var(--ink)", borderRadius: 10,
  border: "1.5px solid var(--border-btn)",
  fontFamily: "'DM Sans', sans-serif", fontSize: 14, fontWeight: 600,
  marginBottom: 8,
};
