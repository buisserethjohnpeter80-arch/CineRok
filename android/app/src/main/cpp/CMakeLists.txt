cmake_minimum_required(VERSION 3.22.1)
project(cinerok_effects LANGUAGES CXX)

add_library(cinerok_effects SHARED cinerok_effects.cpp)
find_library(log-lib log)
target_link_libraries(cinerok_effects ${log-lib})
target_compile_features(cinerok_effects PRIVATE cxx_std_17)
