pushd -q ${${(%):-%x}:A:h} || return
my_location_6ee5d1b="$PWD"
popd -q || return

echo "Hello, 9be1020 from $my_location_6ee5d1b!" >&2
