#include "Composition.hpp"

namespace {
// The legacy UniKey callback has no context parameter. These values are only
// read synchronously during process(), on the calling thread.
thread_local int shiftPressed = 0;
thread_local int capsLockOn = 0;

void keyboardCase(int *shift, int *capsLock) {
    *shift = shiftPressed;
    *capsLock = capsLockOn;
}
}

Composition::Composition() {
    static const bool initialized = [] {
        SetupUnikeyEngine();
        return true;
    }();
    (void)initialized;

    settings_.input.init();
    settings_.input.setIM(UkTelex);
    settings_.macStore.init();
    settings_.vietKey = 1;
    settings_.initialized = 1;
    settings_.charsetId = CONV_CHARSET_XUTF8;
    settings_.options.freeMarking = 1;
    settings_.options.spellCheckEnabled = 1;
    engine_.setCtrlInfo(&settings_);
    engine_.setCheckKbCaseFunc(keyboardCase);
}

void Composition::setInputMethod(UkInputMethod method) {
    if (settings_.input.getIM() != method) {
        reset();
        settings_.input.setIM(method);
    }
}

void Composition::type(char key, bool shift, bool capsLock) {
    shiftPressed = shift;
    capsLockOn = capsLock;

    unsigned char output[1024];
    int erased = 0;
    int size = sizeof(output);
    UkOutputType outputType{};
    engine_.process(static_cast<unsigned char>(key), erased, output, size, outputType);
    applyEdit(erased, output, size);
    if (size == 0) {
        text_.push_back(key);
    }
}

void Composition::backspace() {
    unsigned char output[1024];
    int erased = 0;
    int size = sizeof(output);
    UkOutputType outputType{};
    engine_.processBackspace(erased, output, size, outputType);
    applyEdit(erased, output, size);
    if (text_.empty()) {
        reset();
    }
}

void Composition::reset() {
    text_.clear();
    engine_.reset();
}

void Composition::applyEdit(int erased, const unsigned char *output, int size) {
    // UTF-8 mode reports erased characters, while std::string stores bytes.
    std::size_t end = text_.size();
    while (erased > 0 && end > 0) {
        do {
            --end;
        } while (end > 0 && (static_cast<unsigned char>(text_[end]) & 0xc0) == 0x80);
        --erased;
    }
    text_.resize(end);
    text_.append(reinterpret_cast<const char *>(output), static_cast<std::size_t>(size));
}
