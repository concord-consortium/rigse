import React from "react";
import { act, fireEvent, render, screen } from "@testing-library/react";
import Formsy from "formsy-react";
import TextInput from "../../../../src/library/components/signup/text_input";

describe("When I try to render signup text input", () => {

  it("should render", () => {
    render(
      <Formsy>
        <TextInput name="test" />
      </Formsy>
    );

    // Check if the input is rendered
    expect(screen.getByRole("textbox")).toBeInTheDocument();
    // Check if the input has the correct name attribute
    expect(screen.getByRole("textbox")).toHaveAttribute("name", "test");
  });

  it("waits for a pause in typing before showing an error", () => {
    jest.useFakeTimers();
    const { container } = render(
      <Formsy>
        <TextInput name="test" validations="minLength:6" validationError="Too short" />
      </Formsy>
    );

    fireEvent.change(screen.getByRole("textbox"), { target: { value: "abc" } });
    expect(screen.queryByText("Too short")).not.toBeInTheDocument();
    expect(container.querySelector(".text-input")).not.toHaveClass("error");

    act(() => { jest.advanceTimersByTime(350); });
    expect(screen.getByText("Too short")).toBeInTheDocument();
    expect(container.querySelector(".text-input")).toHaveClass("error");
    jest.useRealTimers();
  });

});
