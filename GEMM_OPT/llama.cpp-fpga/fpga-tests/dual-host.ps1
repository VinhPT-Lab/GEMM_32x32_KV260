param($TestSource='fpga-tests/host.cpp',$OutputName='dual-host')
$bin='C:/VIVADO/Vitis_HLS/2022.2/tps/mingw/8.3.0/win64.o/nt/bin'
$lib='C:/VIVADO/Vitis_HLS/2022.2/tps/win64/msys64/mingw64'
$env:Path="$bin;$lib/bin;$env:Path"
$src='./ggml'
$out='fpga-build/on/ggml/src'
$flags=((Get-Content "$out/ggml-fpga/CMakeFiles/ggml-fpga.dir/flags.make" | Select-String '^CXX_FLAGS = ').Line.Split(' '))[2..14]
& "$bin/g++.exe" "-L$bin/../lib/gcc/x86_64-w64-mingw32/8.3.0" @flags -std=gnu++17 -O2 "-I$src/include" "-I$src/src" "-I$src/src/ggml-fpga" $TestSource (Get-ChildItem "$src/src/ggml-fpga/*.cpp").FullName "$out/ggml-cpu.a" "$out/ggml-base.a" -static -lwinpthread -o fpga-build/$OutputName.exe
if ($LASTEXITCODE -eq 0) { &  "./fpga-build/$OutputName.exe" }
exit $LASTEXITCODE
