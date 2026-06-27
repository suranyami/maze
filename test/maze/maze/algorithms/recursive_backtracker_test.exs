defmodule Maze.Algorithms.RecursiveBacktrackerTest do
  use ExUnit.Case, async: true

  alias Maze.Algorithms.RecursiveBacktracker
  alias Maze.Grid

  describe "on/2" do
    test "generates a maze where all cells are reachable from start" do
      rows = 8
      cols = 8
      grid = Grid.new(rows, cols) |> RecursiveBacktracker.on()

      all_ids = for r <- 0..(rows - 1), c <- 0..(cols - 1), do: {r, c}
      reachable = flood_fill(grid, {0, 0})

      assert MapSet.new(all_ids) == reachable
    end

    test "creates a spanning tree (exactly rows*cols - 1 links)" do
      rows = 6
      cols = 6
      grid = Grid.new(rows, cols) |> RecursiveBacktracker.on(weave_probability: 0.0)

      # A perfect maze (spanning tree) has exactly n-1 passages for n cells.
      # With weaving disabled, every crossing also adds exactly one extra link
      # (we add 2 links for the tunnel but it's still one logical connection).
      # With weave_probability: 0.0 there should be no crossings.
      assert MapSet.size(grid.links) == rows * cols - 1
      assert map_size(grid.crossings) == 0
    end

    test "creates weave crossings when weave_probability > 0" do
      # Run multiple times to avoid flakiness — at least one run should produce crossings
      results =
        for _ <- 1..20 do
          Grid.new(10, 10) |> RecursiveBacktracker.on(weave_probability: 0.8)
        end

      assert Enum.any?(results, fn g -> map_size(g.crossings) > 0 end)
    end

    test "custom start cell works" do
      grid = Grid.new(5, 5) |> RecursiveBacktracker.on(start: {2, 2})
      all_ids = for r <- 0..4, c <- 0..4, do: {r, c}
      reachable = flood_fill(grid, {2, 2})
      assert MapSet.new(all_ids) == reachable
    end
  end

  describe "init/2" do
    test "returns a state with the start cell on the stack" do
      grid = Grid.new(5, 5)
      state = RecursiveBacktracker.init(grid)
      assert state.stack == [{0, 0}]
    end

    test "respects the :start option" do
      grid = Grid.new(5, 5)
      state = RecursiveBacktracker.init(grid, start: {2, 3})
      assert state.stack == [{2, 3}]
    end

    test "grid is unmodified (no links carved yet)" do
      grid = Grid.new(4, 4)
      state = RecursiveBacktracker.init(grid)
      assert MapSet.size(state.grid.links) == 0
    end
  end

  describe "step/1" do
    test "returns {:done, grid} when the stack is empty" do
      grid = Grid.new(3, 3)
      # Build a state with an empty stack to simulate completion.
      state = %RecursiveBacktracker{
        grid: grid,
        mod: Grid,
        stack: [],
        weave_prob: 0.0
      }

      assert {:done, ^grid} = RecursiveBacktracker.step(state)
    end

    test "returns {:continue, new_state} when work remains" do
      grid = Grid.new(3, 3)
      state = RecursiveBacktracker.init(grid, weave_probability: 0.0)
      assert {:continue, _new_state} = RecursiveBacktracker.step(state)
    end

    test "new_state.stack is always non-empty when :continue is returned" do
      grid = Grid.new(4, 4)
      state = RecursiveBacktracker.init(grid, weave_probability: 0.0)

      # Step many times and verify stack is non-empty on each :continue
      result =
        Enum.reduce_while(1..200, state, fn _i, s ->
          case RecursiveBacktracker.step(s) do
            {:continue, new_state} ->
              assert new_state.stack != [], "stack must be non-empty on :continue"
              {:cont, new_state}

            {:done, _grid} ->
              {:halt, :done}
          end
        end)

      # Must have completed within 200 steps on a 4×4 grid
      assert result == :done
    end

    test "after enough steps the grid is fully connected" do
      rows = 5
      cols = 5
      grid = Grid.new(rows, cols)
      state = RecursiveBacktracker.init(grid, weave_probability: 0.0)

      final_grid =
        Enum.reduce_while(1..10_000, state, fn _i, s ->
          case RecursiveBacktracker.step(s) do
            {:continue, new_state} -> {:cont, new_state}
            {:done, g} -> {:halt, g}
          end
        end)

      all_ids = for r <- 0..(rows - 1), c <- 0..(cols - 1), do: {r, c}
      reachable = flood_fill(final_grid, {0, 0})
      assert MapSet.new(all_ids) == reachable
    end

    test "intermediate states have partially-linked grids" do
      grid = Grid.new(5, 5)
      state = RecursiveBacktracker.init(grid, weave_probability: 0.0)
      total_cells = 25

      # After one step, at least one link should exist but not all cells carved
      {:continue, state1} = RecursiveBacktracker.step(state)
      assert MapSet.size(state1.grid.links) >= 1
      assert MapSet.size(state1.grid.links) < total_cells - 1
    end
  end

  describe "on/2 via init+step round-trip" do
    test "on/2 and run-to-completion via step/1 produce equivalent mazes" do
      # Both should produce a fully-connected spanning tree.
      rows = 6
      cols = 6

      # on/2 result
      grid_via_on = Grid.new(rows, cols) |> RecursiveBacktracker.on(weave_probability: 0.0)

      # step/1 result
      state = RecursiveBacktracker.init(Grid.new(rows, cols), weave_probability: 0.0)

      grid_via_step =
        Enum.reduce_while(1..10_000, state, fn _i, s ->
          case RecursiveBacktracker.step(s) do
            {:continue, new_state} -> {:cont, new_state}
            {:done, g} -> {:halt, g}
          end
        end)

      all_ids = for r <- 0..(rows - 1), c <- 0..(cols - 1), do: {r, c}

      assert MapSet.new(all_ids) == flood_fill(grid_via_on, {0, 0})
      assert MapSet.new(all_ids) == flood_fill(grid_via_step, {0, 0})
      assert MapSet.size(grid_via_on.links) == rows * cols - 1
      assert MapSet.size(grid_via_step.links) == rows * cols - 1
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  # Flood-fill from `start`, following open passages, and return all visited ids.
  defp flood_fill(grid, start) do
    do_flood(grid, [start], MapSet.new([start]))
  end

  defp do_flood(_grid, [], visited), do: visited

  defp do_flood(grid, [current | queue], visited) do
    cell = grid.cells[current]

    neighbours =
      [cell.north, cell.south, cell.east, cell.west]
      |> Enum.reject(&is_nil/1)
      |> Enum.filter(fn id ->
        Grid.linked?(grid, current, id) and not MapSet.member?(visited, id)
      end)

    new_visited = Enum.reduce(neighbours, visited, &MapSet.put(&2, &1))
    do_flood(grid, queue ++ neighbours, new_visited)
  end
end
