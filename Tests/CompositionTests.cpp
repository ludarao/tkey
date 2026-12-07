#include "Composition.hpp"

#include <cassert>
#include <iostream>

static void type(Composition &word, const std::string &keys) {
    for (char key : keys) {
        word.type(key, key >= 'A' && key <= 'Z', false);
    }
}

int main() {
    Composition word;
    word.type('t', false, false);
    assert(word.text() == "t");
    word.type('e', false, false);
    assert(word.text() == "te");
    word.type('r', false, false);
    assert(word.text() == "tẻ");

    Composition otherField;
    type(otherField, "Vieetj");
    assert(otherField.text() == "Việt");

    word.type('r', false, false);
    assert(word.text() == "ter");
    type(word, "minal");
    assert(word.text() == "terminal");

    word.reset();
    type(word, "tieengs");
    assert(word.text() == "tiếng");
    word.backspace();
    assert(word.text() == "tiến");

    word.reset();
    type(word, "terr");
    word.backspace();
    assert(word.text() == "te");
    type(word, "r");
    assert(word.text() == "tẻ");
    word.backspace();
    assert(word.text() == "t");
    word.backspace();
    assert(word.text().empty());
    type(word, "terr");
    assert(word.text() == "ter");

    word.setInputMethod(UkVni);
    assert(word.text().empty());
    type(word, "tie6ng1");
    assert(word.text() == "tiếng");
    word.backspace();
    assert(word.text() == "tiến");
    word.setInputMethod(UkTelex);
    type(word, "Vieetj");
    assert(word.text() == "Việt");

    std::cout << "UniKey composition checks passed\n";
}
