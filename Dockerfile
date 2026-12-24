# SYMROS environment (see SETUP.md)
#
#   docker build -t symros .
#   docker run -it --rm symros
#
# The repository is copied to /home/ubuntu/symros, the path that all SYMROS
# scripts hard-code.

FROM ubuntu:22.04

ARG DEBIAN_FRONTEND=noninteractive
ARG USER_UID=1000
ARG USER_GID=1000
SHELL ["/bin/bash", "-c"]

# ---------------------------------------------------------------------------
# Toolchain: clang-12 / LLVM-12 (used by symcc, clang-util and conc builds)
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential cmake ninja-build git curl wget ca-certificates gnupg \
        lsb-release sudo gdb file python3 python3-pip python3-dev \
        clang-12 llvm-12 llvm-12-dev libclang-12-dev libclang-cpp12-dev lld-12 \
        libz3-dev zlib1g-dev libyaml-dev libatomic1 \
    && rm -rf /var/lib/apt/lists/*

# clang-util/CMakeLists.txt expects LLVM under /usr/local/llvm
RUN ln -s /usr/lib/llvm-12 /usr/local/llvm

# ---------------------------------------------------------------------------
# ROS 2 Humble (ament / colcon toolchain)
# ---------------------------------------------------------------------------
RUN curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key \
        -o /usr/share/keyrings/ros-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros2/ubuntu $(lsb_release -cs) main" \
        > /etc/apt/sources.list.d/ros2.list \
    && apt-get update && apt-get install -y --no-install-recommends \
        ros-humble-ros-base python3-colcon-common-extensions \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------------------
# System packages (SETUP.md section 5; python3-orocos-kdl is python3-pykdl on 22.04)
# ---------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        libtinyxml2-dev libssl-dev libeigen3-dev python3-numpy python3-lark \
        libasio-dev qtbase5-dev uuid-dev libgtest-dev libcurl4-openssl-dev \
        libbullet-dev python3-pykdl liborocos-kdl-dev libopencv-dev \
        libboost-all-dev libgraphicsmagick1-dev libgraphicsmagick++1-dev \
        libxtensor-dev libomp-dev libompl-dev libsuitesparse-dev libceres-dev \
        libnanoflann-dev libgeographic-dev geographiclib-tools \
    && rm -rf /var/lib/apt/lists/*

# Python packages (SETUP.md sections 4, 5). The code does `import z3`, which
# is provided by z3-solver (the PyPI package "z3" is unrelated).
RUN pip3 install --no-cache-dir \
        "empy==3.3.4" "numpy<2" z3-solver pandas black scipy \
        autograd func_timeout bitstring pyyaml

# ---------------------------------------------------------------------------
# User + sources
# ---------------------------------------------------------------------------
RUN groupadd -g ${USER_GID} ubuntu \
    && useradd -m -u ${USER_UID} -g ${USER_GID} -s /bin/bash ubuntu \
    && echo 'ubuntu ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/ubuntu

USER ubuntu
WORKDIR /home/ubuntu/symros
COPY --chown=ubuntu:ubuntu . /home/ubuntu/symros

# Prebuilt libc++ shipped with the repo (SETUP.md section 2)
ENV SYMCC_LIBCXX_PATH=/home/ubuntu/symros/libcxx_clang_install

# 1. symcc compiler: symbolic execution + bug-guided exploration variants
RUN cd SYMROS/symcc \
    && mkdir -p build && cd build \
    && cmake -G Ninja -DSYMCC_RT_BACKEND=simple -DZ3_TRUST_SYSTEM_VERSION=on \
             -DLLVM_DIR=/usr/lib/llvm-12/lib/cmake/llvm .. \
    && ninja \
    && cd .. && mkdir -p build_check && cd build_check \
    && cmake -G Ninja -DSYMCC_RT_BACKEND=simple -DZ3_TRUST_SYSTEM_VERSION=on \
             -DOVERFLOW_CHECK=ON -DBOUND_CHECK=ON \
             -DLLVM_DIR=/usr/lib/llvm-12/lib/cmake/llvm .. \
    && ninja

# clang-util (AST tools used by SYMROS)
RUN cd SYMROS/clang-util \
    && mkdir -p build && cd build \
    && cmake -G Ninja -DCMAKE_C_COMPILER=clang-12 -DCMAKE_CXX_COMPILER=clang++-12 .. \
    && ninja

# 3. ros-nodds runtime (symbolic + concrete)
RUN cd SYMROS/ros-nodds && ./build.sh sym && ./build.sh conc

RUN echo 'source /opt/ros/humble/setup.bash' >> ~/.bashrc

WORKDIR /home/ubuntu/symros/SYMROS
CMD ["/bin/bash"]
