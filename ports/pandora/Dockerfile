# Adapted from BennuGD64, zlib license. See ports/pandora/docs/toolchain.LICENSE.
# OpenPandora homebrew toolchain (linux/amd64: Ångström cross gcc is x86_64).
#   docker build --platform linux/amd64 -t rombundler-pandora \
#     -f ports/pandora/Dockerfile ports/
#   docker run --platform linux/amd64 --rm -v "$PWD":/src -w /src \
#     rombundler-pandora cmake --preset pandora
#
# Toolchain only: does not clone this repo or bake ROMBundler into the image.
# Compiler, sysroot, CMake, and Ninja come from
# scummvm/dockerized-toolchains:openpandora (GCC 8.3, glibc 2.9).

FROM scummvm/dockerized-toolchains:openpandora

ENV DEBIAN_FRONTEND=noninteractive \
    PLATFORM=pandora \
    PATH="/opt/openpandora/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
        zip \
        git \
        make \
        squashfs-tools \
    && rm -rf /var/lib/apt/lists/* \
    && git config --system --add safe.directory '*' \
    && chmod -R a+rX /opt/openpandora

WORKDIR /src
CMD ["bash"]
