/*
 * Embedded (GamingOverlayHost) window helpers.
 *
 * The host embeds NP2kai as a WS_CHILD window of its viewport. Fullscreen mode
 * adds WS_POPUP to that child, and GetParent() returns the *owner* for a window
 * with WS_POPUP (NULL here), not the real parent. All embedded checks therefore
 * have to use GetAncestor(GA_PARENT), which reports the parent regardless of the
 * POPUP bit.
 */
#ifndef NP2_EMBED_H
#define NP2_EMBED_H

#include <windows.h>

static HWND np2embed_parent(HWND hWnd) {
	HWND parent;
	if (hWnd == NULL) {
		return NULL;
	}
	parent = GetAncestor(hWnd, GA_PARENT);
	if ((parent == NULL) || (parent == GetDesktopWindow())) {
		return NULL;
	}
	return parent;
}

static BOOL np2embed_isembedded(HWND hWnd) {
	return (np2embed_parent(hWnd) != NULL) ? TRUE : FALSE;
}

#endif /* NP2_EMBED_H */
