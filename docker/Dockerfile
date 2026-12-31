# Debian 13 (trixie) armhf build environment for the Wazuh agent.
# Built and run with --platform linux/arm/v7 under QEMU on x86_64 hosts.
FROM debian:trixie

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential \
        debhelper \
        devscripts \
        equivs \
        fakeroot \
        sudo \
        cmake \
        curl \
        ca-certificates \
        wget \
        git \
        unzip \
        zip \
        clang \
        libelf-dev \
        libexpat1-dev \
        zlib1g-dev \
        autoconf \
        automake \
        libtool \
        pkg-config \
        bison \
        flex \
        gawk \
        perl \
        m4 \
        gettext \
        checkpolicy \
        semodule-utils \
        selinux-basics \
        libaudit-dev \
        linux-libc-dev \
        procps \
        file \
        python3 \
        patch \
        bzip2 \
        xz-utils \
    && rm -rf /var/lib/apt/lists/*
