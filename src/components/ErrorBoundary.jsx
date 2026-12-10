import { Component } from "react";

// Last-resort fallback so a rendering bug shows a way out instead of a blank page.
export default class ErrorBoundary extends Component {
  constructor(props) {
    super(props);
    this.state = { hasError: false };
  }

  static getDerivedStateFromError() {
    return { hasError: true };
  }

  componentDidCatch(error) {
    // Log only the message — never list contents.
    console.error("App crashed:", error?.name, error?.message);
  }

  render() {
    if (!this.state.hasError) return this.props.children;
    return (
      <div role="alert" style={{
        minHeight: "100dvh", display: "flex", alignItems: "center", justifyContent: "center",
        padding: 24, background: "var(--bg, transparent)", fontFamily: "'DM Sans', sans-serif",
      }}>
        <div style={{
          width: "100%", maxWidth: 340, background: "var(--paper, #faf8f4)", borderRadius: 14,
          padding: "28px 24px 20px", boxShadow: "0 8px 32px rgba(0,0,0,.12)", textAlign: "center",
        }}>
          <span aria-hidden="true" style={{ fontSize: 36, display: "block", marginBottom: 8 }}>📝</span>
          <p style={{ fontFamily: "'Patrick Hand', cursive", fontSize: 24, fontWeight: 600, color: "var(--ink, #3a3429)", marginBottom: 6 }}>
            Something went wrong
          </p>
          <p style={{ fontSize: 13, color: "var(--ink-muted, #777)", marginBottom: 18 }}>
            Your list is saved on this device. Reloading usually fixes this.
          </p>
          <button onClick={() => window.location.reload()} style={{
            width: "100%", padding: "11px", border: "none", cursor: "pointer",
            background: "var(--ink, #3a3429)", color: "var(--paper, #faf8f4)", borderRadius: 10,
            fontFamily: "'DM Sans', sans-serif", fontSize: 14, fontWeight: 600,
          }}>
            Reload
          </button>
        </div>
      </div>
    );
  }
}
