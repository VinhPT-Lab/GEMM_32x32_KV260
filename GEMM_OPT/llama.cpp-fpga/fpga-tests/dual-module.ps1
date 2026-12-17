$bin='C:/VIVADO/Vitis_HLS/2022.2/tps/mingw/8.3.0/win64.o/nt/bin'
$lib='C:/VIVADO/Vitis_HLS/2022.2/tps/win64/msys64/mingw64'
$env:Path="$bin;$lib/bin;$env:Path"
$src='./ggml'
$out='fpga-build/on/ggml/src'
$flags=((Get-Content "$out/ggml-fpga/CMakeFiles/ggml-fpga.dir/flags.make" | Select-String '^CXX_FLAGS = ').Line.Split(' '))[2..14]

$defs=((Get-Content 'fpga-build/dl2/ggml/src/ggml-fpga/CMakeFiles/ggml-fpga.dir/flags.make' | Select-String '^CXX_DEFINES = ').Line.Split(' '))[2..9]
& "$bin/g++.exe" "-L$bin/../lib/gcc/x86_64-w64-mingw32/8.3.0" @flags @defs "-I$src/include" "-I$src/src" "-I$src/src/ggml-fpga" (Get-ChildItem "$src/src/ggml-fpga/*.cpp").FullName "$lib/x86_64-w64-mingw32/lib/libwinpthread.dll.a" fpga-build/dl2/ggml/src/libggml-base.dll.a -shared -static -o fpga-build/dual-module.dll
if ($LASTEXITCODE) { exit $LASTEXITCODE }
foreach ($mode in 'off','mem_opt','v21','unknown') {
    $env:GGML_FPGA_MODE=$mode
    python fpga-tests/probe.py fpga-build/dual-module.dll (Resolve-Path fpga-build/dl2/bin).Path $bin "$lib/bin"
    if ($LASTEXITCODE) { exit $LASTEXITCODE }
}
