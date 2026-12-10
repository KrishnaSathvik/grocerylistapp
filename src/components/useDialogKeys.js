import { useEffect, useRef } from "react";

// Shared modal behaviour: Escape closes, focus moves into the dialog on open
// (to `initialFocusRef` if given) and returns to the previously focused
// element on close. Purely behavioural — no visual changes.
export default function useDialogKeys(onClose, initialFocusRef) {
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;

  useEffect(() => {
    const previouslyFocused = typeof document !== "undefined" ? document.activeElement : null;
    try { initialFocusRef?.current?.focus({ preventScroll: true }); } catch {}

    const onKeyDown = (e) => {
      if (e.key === "Escape") {
        e.stopPropagation();
        onCloseRef.current?.();
      }
    };
    document.addEventListener("keydown", onKeyDown);
    return () => {
      document.removeEventListener("keydown", onKeyDown);
      try { previouslyFocused?.focus?.({ preventScroll: true }); } catch {}
    };
  }, [initialFocusRef]);
}
