CPPFLAGS += -Iinclude
WARN = -Wall -Wextra -Wpedantic
CXXFLAGS += -std=c++17 -O3 $(WARN)
CFLAGS += -std=c11 -O3 $(WARN)
SCALAR = -fno-tree-vectorize -fno-tree-slp-vectorize

.PHONY: all clean host-test
all: libfpgt.a basic_gemm benchmark

libfpgt.a: fpgt.o transport.o
	$(AR) rcs $@ $^

fpgt.o transport.o: %.o: src/%.cpp src/internal.hpp include/fpgt.h src/fpga-uapi.h
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -c $< -o $@

basic_gemm.o: examples/basic_gemm.c include/fpgt.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

basic_gemm: basic_gemm.o libfpgt.a
	$(CXX) $(LDFLAGS) $^ -o $@

benchmark: examples/benchmark.cpp libfpgt.a include/fpgt.h
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) $(SCALAR) $(LDFLAGS) $< libfpgt.a -o $@

host-test: tests/mock.cpp src/fpgt.cpp src/internal.hpp examples/basic_gemm.c include/fpgt.h
	$(CC) $(CPPFLAGS) $(CFLAGS) -Dmain=check_examples -c examples/basic_gemm.c -o host_basic.o
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -Isrc tests/mock.cpp src/fpgt.cpp host_basic.o $(LDFLAGS) -o host_test
	./host_test

clean:
	rm -f fpgt.o transport.o basic_gemm.o libfpgt.a basic_gemm benchmark host_basic.o host_test
