#pragma once
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

// Borrowed UTF-8, valid only for the duration of the call. The language
// result is 0 for unrecognized, 1 for English, 2 for Chinese.
typedef struct { const uint8_t * _Nullable base; size_t size; } PanelString;
typedef struct { size_t start, length; } PanelSpan;
typedef struct { double x, y, w, h; } PanelRect;
uint8_t panel_language(PanelString tag);
// Non-ASCII versions use the existing Swift grapheme parser.
bool panel_normalized(PanelString raw, PanelSpan * _Nonnull output);
bool panel_newer(PanelString a, PanelString b, bool * _Nonnull output);
bool panel_anchor(PanelRect button, PanelRect visible, PanelRect full,
                  double width, double height, PanelRect * _Nonnull output);
PanelRect panel_corner(PanelRect visible, double width, double height);
bool panel_refresh_badge(bool visible, bool forced, bool has_observers);
