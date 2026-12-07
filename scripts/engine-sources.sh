# Sourced from the project root by build.sh and test.sh.
unikey_flags=(
  -std=c++11 -DUNIKEY_INPUT_METHOD_ONLY -Wno-write-strings -Wno-narrowing -I Sources -I Vendor/UniKey/ukengine
  -I Vendor/UniKey/vnconv -I Vendor/UniKey/byteio
)
unikey_sources=(
  Sources/Composition.cpp
  Vendor/UniKey/ukengine/{ukengine,inputproc,mactab,usrkeymap}.cpp
  Vendor/UniKey/vnconv/{charset,convert,data,error,pattern}.cpp
  Vendor/UniKey/byteio/byteio.cpp
)
