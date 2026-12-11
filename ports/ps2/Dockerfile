# Adapted from BennuGD64, zlib license. See ports/ps2/docs/toolchain.LICENSE.
# PlayStation 2 homebrew toolchain (linux/amd64: EE host tools are x86_64).
#   docker build --platform linux/amd64 -t rombundler-ps2 \
#     -f ports/ps2/Dockerfile ports/
#   docker run --platform linux/amd64 --rm -v "$PWD":/src -w /src \
#     rombundler-ps2 cmake --preset ps2
#
# Toolchain only: does not clone this repo or bake ROMBundler into the image.
# Compiler, ps2sdk, gsKit, and bin2c come from ps2dev/ps2dev.
# Host gcc/ninja/cmake are added for CMake builds.

FROM ps2dev/ps2dev:latest

ENV PLATFORM=ps2 \
    PS2DEV=/usr/local/ps2dev \
    PS2SDK=/usr/local/ps2dev/ps2sdk \
    GSKIT=/usr/local/ps2dev/gsKit \
    PATH="/usr/local/ps2dev/bin:/usr/local/ps2dev/ee/bin:/usr/local/ps2dev/iop/bin:/usr/local/ps2dev/dvp/bin:/usr/local/ps2dev/ps2sdk/bin:${PATH}"

RUN apk add --no-cache \
        bash \
        cmake \
        gcc \
        g++ \
        git \
        make \
        musl-dev \
        ninja \
        pkgconf \
        python3 \
        xorriso \
        zip \
    && git config --system --add safe.directory '*'

WORKDIR /src
CMD ["bash"]
