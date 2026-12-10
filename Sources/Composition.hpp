#pragma once

#include <string>

#include "ukengine.h"

class Composition {
public:
    Composition();

    Composition(const Composition &) = delete;
    Composition &operator=(const Composition &) = delete;

    void setInputMethod(UkInputMethod method);
    void type(char key, bool shift, bool capsLock);
    void backspace();
    void reset();
    const std::string &text() const { return text_; }

private:
    void applyEdit(int erased, const unsigned char *output, int size);

    UkSharedMem settings_{};
    UkEngine engine_;
    std::string text_;
    // Beyond the engine budget the suffix is literal; keep the engine prefix intact.
    std::size_t engineKeys_ = 0;
    std::size_t literalTail_ = 0;
};
